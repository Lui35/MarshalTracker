import Combine
import Foundation

func monthStart(_ date: Date) -> Date {
  calendar.dateInterval(of: .month, for: date)!.start
}

extension Array where Element == Shift {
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
      if let i = result.firstIndex(where: { row.local ? $0.matches(row) : row.id == $0.id }) {
        if row.local { result[i].previousID = row.id }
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
  func save(_ item: Shift) throws {
    guard !busy else { throw Issue("Wait for sync to finish.") }
    var copy = ledger
    try copy.insert(item)
    try commit(copy)
  }
  func toggle(_ item: Shift) throws {
    guard !busy else { throw Issue("Wait for sync to finish.") }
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
    defer { busy = false }
    var copy = ledger
    if current.local {
      copy.discarded = (copy.discarded ?? []) + [current]
    } else {
      guard let service else { throw Issue("Reconnect Notion before moving this event to Trash.") }
      try await service.trash(current.id)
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
    guard let service, !busy, !unreadable else { return }
    busy = true
    defer { busy = false }
    error = ""
    do {
      var copy = ledger
      let remote = try await service.fetch()
      copy.merge(remote)
      try commit(copy)
      var added = false
      for i in copy.rows.indices where copy.rows[i].pending {
        try await Task.sleep(for: .milliseconds(360))
        let row = copy.rows[i]
        if row.local {
          copy.rows[i].previousID = row.id
          copy.rows[i].id = try await service.add(row)
          copy.rows[i].local = false
          added = true
        } else {
          guard remote.contains(where: { $0.id == row.id }) else {
            throw Issue("Couldn’t find \(row.title) in Notion. Check the original record.")
          }
          try await service.update(row)
        }
        copy.rows[i].changed = false
        try commit(copy)
      }
      if added {
        try await Task.sleep(for: .milliseconds(360))
        let refreshed = try await service.fetch()
        guard copy.rows.allSatisfy({ r in refreshed.contains { $0.id == r.id } }) else {
          throw Issue("Waiting for Notion to refresh. Pull down to retry.")
        }
        copy.merge(refreshed)
      }
      copy.lastSync = Date()
      try commit(copy)
    } catch { self.error = error.localizedDescription }
  }
}
