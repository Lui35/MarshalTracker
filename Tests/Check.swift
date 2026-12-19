import Foundation

final class Mock: Service {
  var rows = [Shift]()
  var dropped = true
  var onAdd: (@MainActor () throws -> Void)?
  var count = 0
  var failTrash = true
  func trash(_ id: String) async throws {
    if failTrash { throw URLError(.notConnectedToInternet) }
    rows.removeAll { $0.id == id }
  }
  func fetch() async throws -> [Shift] { rows }
  func add(_ shift: Shift) async throws -> String {
    count += 1
    var result = shift
    result.local = false
    result.id = "remote-\(count)"
    result.timeChanged = nil
    result.submitted = nil
    result.amount = shift.estimate
    result.changed = false
    rows.append(result)
    try await onAdd?()
    if dropped {
      dropped = false
      throw URLError(.timedOut)
    }
    return result.id
  }
  func update(_ row: Shift) async throws {
    let i = rows.firstIndex { $0.id == row.id }!
    if row.edits["Paid"] != nil { rows[i].paid = row.paid }
    if row.edits["Date"] != nil {
      rows[i].start = row.start
      rows[i].end = row.end
      rows[i].amount = row.estimate
    }
  }
}

@main struct Check {
  @MainActor static func main() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let service = Mock()
    let start = stamp("2026-12-19T22:00:00+03:00")!
    var row = Shift(name: "Track Day", start: start, end: start.addingTimeInterval(8 * 3600))
    precondition(row.estimate == 20)
    row.end = start.addingTimeInterval(10 * 3600)
    precondition(row.estimate == 30 && row.minutes == 600)
    let payload = try JSONSerialization.data(withJSONObject: row.properties)
    precondition(String(decoding: payload, as: UTF8.self).contains("2026-12-20T08:00:00+03:00"))
    try Store(file: file, mock: service).save(row)
    let store = Store(file: file, mock: service)
    precondition(store.rows.count == 1)
    await store.sync()
    precondition(!store.error.isEmpty && store.rows.first!.local)
    await store.sync()
    precondition(store.rows.count == 1 && service.count == 1 && !store.rows[0].pending)
    try store.toggle(store.rows[0])
    await store.sync()
    precondition(service.rows[0].paid && !store.rows[0].pending)
    let data = Data(
      #"{"id":"test","properties":{"Name":{"title":[{"plain_text":"Race"}]},"Date":{"date":{"start":"2026-12-19T07:00:00.000+03:00","end":"2026-12-19T17:00:00.000+03:00"}},"Paid":{"status":{"name":"Not Paid"}},"To Pay":{"formula":{"number":30}},"To Be Paid At":{"formula":{"date":{"start":"2027-02-01"}}}}}"#
        .utf8)
    let decoded = try JSONDecoder().decode(Record.self, from: data).shift()
    precondition(
      decoded.due != nil && decoded.amount == 30 && decoded.minutes == 600 && !decoded.paid)
    var later = decoded
    later.due = stamp("2027-02-28")
    later.start = stamp("2027-01-01")!
    var paid = decoded
    paid.paid = true
    let list = [decoded, later, paid, row]
    let feb = stamp("2027-02-01")!
    precondition(list.payments[feb]?.sum == 60 && list.payments[nil]?.count == 1)
    precondition(list.nextPayment(asOf: stamp("2027-02-27")!) == feb)
    precondition(list.nextPayment(asOf: stamp("2027-03-01")!) == nil)
    precondition(list.byYear[2026]?.sum == 90 && list.byYear[2027]?.sum == 30)
    do {
      try await store.remove(store.rows[0])
      preconditionFailure()
    } catch {}
    precondition(store.rows.count == 1 && service.rows.count == 1)
    service.failTrash = false
    try await store.remove(store.rows[0])
    await store.sync()
    precondition(store.rows.isEmpty && service.rows.isEmpty)
    try store.save(row)
    try await store.remove(row)
    let reopened = Store(file: file, mock: service)
    precondition(reopened.rows.isEmpty && reopened.ledger.discarded?.count == 1)
    try reopened.restore(row)
    precondition(reopened.rows.count == 1 && reopened.ledger.discarded?.isEmpty == true)
    precondition([row].completed(at: row.end.addingTimeInterval(-1)).isEmpty)
    precondition([row].completed(at: row.end).count == 1)
    let extra = row.end.addingTimeInterval(1800)
    try reopened.editTimes(row.id, start: start, end: extra)
    let editing = Store(file: file, mock: service)
    precondition(editing.rows[0].end == extra && editing.rows[0].pay == 32.5)
    service.onAdd = {
      service.onAdd = nil
      try editing.editTimes(row.id, start: start, end: extra.addingTimeInterval(1800))
      try editing.save(Shift(name: "Next race", start: start, end: extra))
      Task { await editing.sync() }
    }
    await editing.sync()
    precondition(editing.rows.count == 2 && service.rows.count == 2)
    let posted = editing.current(row.id)!
    precondition(!posted.pending && posted.amount == 35 && posted.minutes == 660)
    service.rows[0].paid = true
    try editing.editTimes(posted.id, start: start, end: extra)
    let edited = editing.current(posted.id)!
    precondition(edited.edits["Date"] != nil && edited.edits["Paid"] == nil && edited.amount == nil)
    await editing.sync()
    precondition(
      service.rows[0].paid && service.rows[0].end == extra
        && editing.current(row.id)?.amount == 32.5)
    service.dropped = true
    let lost = Shift(name: "Lost response", start: start, end: extra)
    try editing.save(lost)
    await editing.sync()
    try editing.editTimes(lost.id, start: start, end: row.end)
    await editing.sync()
    precondition(
      service.rows.count == 3 && editing.current(lost.id)?.minutes == 600
        && service.rows.last?.end == row.end)
    print(
      "Passed: finish boundary, offline time edits, edits and inserts during upload, payment preservation, lost-response editing"
    )
    print(
      "Passed: month grouping, past months, year totals, failed and successful trash, local recovery"
    )
    print(
      "Passed: pay, overnight range, Notion decoding, offline relaunch, lost response, deduplication, paid status"
    )
  }
}
