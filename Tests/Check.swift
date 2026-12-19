import Foundation

final class Mock: Service {
  var rows = [Shift]()
  var dropped = true
  var count = 0
  func fetch() async throws -> [Shift] { rows }
  func add(_ shift: Shift) async throws -> String {
    count += 1
    var result = shift
    result.local = false
    result.id = "remote"
    result.amount = shift.estimate
    result.changed = false
    rows.append(result)
    if dropped {
      dropped = false
      throw URLError(.timedOut)
    }
    return result.id
  }
  func update(_ row: Shift) async throws { rows[0].paid = row.paid }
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
    print(
      "Passed: pay, overnight range, Notion decoding, offline relaunch, lost response, deduplication, paid status"
    )
  }
}
