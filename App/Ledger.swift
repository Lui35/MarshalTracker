import Combine
import Foundation

func monthStart(_ date: Date) -> Date {
  calendar.dateInterval(of: .month, for: date)!.start
}

extension Array where Element == Shift {
  func completed(at now: Date) -> [Shift] { filter { $0.finished(at: now) } }
  var sum: Double { reduce(0) { $0 + $1.pay } }
  var byYear: [Int: [Shift]] {
    Dictionary(grouping: self) { calendar.component(.year, from: $0.start) }
  }
  var payments: [Date?: [Shift]] {
    Dictionary(grouping: filter { !$0.paid }) { $0.due.map(monthStart) }
  }
  func nextPayment(asOf date: Date) -> Date? {
    payments.keys.compactMap { $0 }.filter { $0 >= monthStart(date) }.min()
  }
}

struct Ledger: Codable {
  var discarded: [Shift]?
  var rows = [Shift]()
  var lastSync: Date?
  mutating func insert(_ item: Shift) throws {
    guard item.valid else { throw Issue("Enter a name and check the times.") }
    guard !rows.contains(where: { $0.matches(item) }) else {
      throw Issue("This event is already saved.")
    }
    rows.append(item)
  }
  mutating func merge(_ remote: [Shift]) {
    var result = remote
    for i in result.indices {
      result[i].previousID = rows.first(where: { $0.id == result[i].id })?.previousID
    }
    for row in rows where row.pending {
      if let i = result.firstIndex(where: {
        row.local
          ? ($0.matches(row)
            || ($0.title == row.title && $0.start == row.submitted?.start
              && $0.end == row.submitted?.end))
          : row.id == $0.id
      }) {
        if row.local { result[i].previousID = row.id }
        if row.timeChanged == true && (row.start != result[i].start || row.end != result[i].end) {
          result[i].start = row.start
          result[i].end = row.end
          result[i].timeChanged = true
          result[i].amount = nil
          result[i].due = row.due
        }
        if row.changed && result[i].paid != row.paid {
          result[i].paid = row.paid
          result[i].changed = true
        }
      } else {
        result.append(row)
      }
    }
    rows = result
  }
}

@MainActor final class Store: ObservableObject {
  @Published var ledger = Ledger()
  @Published var busy = false
  @Published var error = ""
  @Published var connected = false
  private var service: Service?
  private let file: URL
  private var unreadable = false
  private var requested = false
  @Published var now = Date()
  var completed: [Shift] { rows.completed(at: now) }
  func current(_ id: String) -> Shift? { ledger.rows.first { $0.id == id || $0.previousID == id } }
  var rows: [Shift] { ledger.rows.sorted { $0.start > $1.start } }
  init(
    file: URL = URL.applicationSupportDirectory.appending(path: "events.json"), mock: Service? = nil
  ) {
    self.file = file
    if FileManager.default.fileExists(atPath: file.path) {
      do { ledger = try JSONDecoder().decode(Ledger.self, from: Data(contentsOf: file)) } catch {
        unreadable = true
        self.error = "Couldn’t open local records. Saving is paused to protect your events."
      }
    }
    let key = mock == nil ? Vault.load() : ""
    let id = UserDefaults.standard.string(forKey: "sourceID") ?? ""
    service = mock ?? (key.isEmpty || id.isEmpty ? nil : Notion(token: key, source: id))
    connected = service != nil
  }
  func commit(_ value: Ledger) throws {
    guard !unreadable else { throw Issue(error) }
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtection])
    ledger = value
  }
  func connect(_ token: String, source: String = "") throws {
    guard !busy else { throw Issue("Wait for sync to finish.") }
    let id = source.trimmingCharacters(in: .whitespacesAndNewlines)
    if !token.isEmpty {
      guard
        UUID(uuidString: id) != nil
          || id.range(of: "^[A-Fa-f0-9]{32}$", options: .regularExpression) != nil
      else { throw Issue("Enter the Notion data source ID, with or without hyphens.") }
      if let previous = UserDefaults.standard.string(forKey: "sourceID"),
        previous.replacingOccurrences(of: "-", with: "").lowercased()
          != id.replacingOccurrences(of: "-", with: "").lowercased(),
        !ledger.rows.isEmpty || ledger.discarded?.isEmpty == false
      {
        throw Issue("Use a separate app data container for a different database.")
      }
    }
    try Vault.save(token)
    if !token.isEmpty { UserDefaults.standard.set(id, forKey: "sourceID") }
    service = token.isEmpty ? nil : Notion(token: token, source: id)
    connected = service != nil
    error = ""
  }
  func editTimes(_ id: String, start: Date, end: Date) throws {
    var copy = ledger
    guard let i = copy.rows.firstIndex(where: { $0.id == id || $0.previousID == id }) else {
      throw Issue("This event is no longer available.")
    }
    var row = copy.rows[i]
    guard end.timeIntervalSince(start) >= 60 else {
      throw Issue("Choose an end time after the start.")
    }
    if start == row.start && end == row.end { return }
    if monthStart(start) != monthStart(row.start) { row.due = nil }
    row.start = start
    row.end = end
    row.amount = nil
    row.timeChanged = true
    guard !copy.rows.contains(where: { $0.id != row.id && $0.matches(row) }) else {
      throw Issue("An event with these times already exists.")
    }
    copy.rows[i] = row
    try commit(copy)
  }
  func save(_ item: Shift) throws {
    var copy = ledger
    try copy.insert(item)
    try commit(copy)
  }
  func toggle(_ item: Shift) throws {
    var copy = ledger
    guard let i = copy.rows.firstIndex(where: { $0.id == item.id }) else {
      throw Issue("Refresh this event first.")
    }
    copy.rows[i].paid.toggle()
    copy.rows[i].changed = true
    try commit(copy)
  }
  func remove(_ item: Shift) async throws {
    guard !busy, let current = ledger.rows.first(where: { $0.id == item.id }) else {
      throw Issue("Refresh the event and try again.")
    }
    busy = true
    defer {
      busy = false
      if requested { Task { await self.sync() } }
    }
    if !current.local {
      guard let service else { throw Issue("Reconnect Notion before moving this event to Trash.") }
      try await service.trash(current.id)
    }
    var copy = ledger
    if current.local {
      copy.discarded = (copy.discarded ?? []) + [current]
    }
    copy.rows.removeAll { $0.id == current.id }
    try commit(copy)
  }
  func restore(_ item: Shift) throws {
    guard !busy, let row = ledger.discarded?.first(where: { $0.id == item.id }) else {
      throw Issue("Try again after syncing.")
    }
    var copy = ledger
    try copy.insert(row)
    copy.discarded?.removeAll { $0.id == item.id }
    try commit(copy)
  }
  func sync() async {
    guard let service, !unreadable else { return }
    if busy {
      requested = true
      return
    }
    busy = true
    defer { busy = false }
    error = ""
    do {
      repeat {
        requested = false
        let remote = try await service.fetch()
        // Always read the latest ledger after network waits. Users can save while syncing.
        var copy = ledger
        copy.merge(remote)
        try commit(copy)
        var refresh = false
        for id in copy.rows.filter(\.pending).map(\.id) {
          try await Task.sleep(for: .milliseconds(360))
          guard let sent = current(id), sent.pending else { continue }
          var newID: String?
          if sent.local {
            var snapshot = ledger
            if let i = snapshot.rows.firstIndex(where: { $0.id == id }) {
              snapshot.rows[i].submitted = DateInterval(start: sent.start, end: sent.end)
              try commit(snapshot)
            }
            newID = try await service.add(sent)
            refresh = true
          } else {
            guard remote.contains(where: { $0.id == id }) else {
              throw Issue("Couldn’t find \(sent.title) in Notion. Check the original record.")
            }
            try await service.update(sent)
            if sent.timeChanged == true { refresh = true }
          }
          var latest = ledger
          guard let i = latest.rows.firstIndex(where: { $0.id == id }) else { continue }
          var row = latest.rows[i]
          if let newID {
            row.previousID = id
            row.id = newID
            row.local = false
            row.submitted = nil
          }
          if row.paid == sent.paid { row.changed = false }
          if row.start == sent.start && row.end == sent.end { row.timeChanged = nil }
          latest.rows[i] = row
          try commit(latest)
        }
        if refresh {
          try await Task.sleep(for: .milliseconds(360))
          let refreshed = try await service.fetch()
          let index = Dictionary(
            refreshed.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
          var latest = ledger
          for i in latest.rows.indices {
            let row = latest.rows[i]
            guard !row.local, let server = index[row.id], server.start == row.start,
              server.end == row.end
            else { continue }
            latest.rows[i].amount = server.amount
            latest.rows[i].due = server.due
          }
          try commit(latest)
        }
        var latest = ledger
        latest.lastSync = Date()
        try commit(latest)
      } while requested
    } catch { self.error = error.localizedDescription }
  }
}
