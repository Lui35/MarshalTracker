import Foundation
import Security

let zone = TimeZone(identifier: "Asia/Bahrain")!
let calendar: Calendar = {
  var c = Calendar(identifier: .gregorian)
  c.locale = Locale(identifier: "en_GB")
  c.timeZone = zone
  return c
}()
func stamp(_ text: String?) -> Date? {
  guard let text else { return nil }
  let f = ISO8601DateFormatter()
  if text.count == 10 { return f.date(from: text + "T00:00:00+03:00") }
  if let d = f.date(from: text) { return d }
  f.formatOptions.insert(.withFractionalSeconds)
  return f.date(from: text)
}

struct Shift: Codable, Identifiable {
  var id = UUID().uuidString
  var previousID: String?
  var local = true
  var changed = false
  var timeChanged: Bool?
  // Retain the submitted range if an upload times out while its times are being edited.
  var submitted: DateInterval?
  func finished(at now: Date) -> Bool { end <= now }
  var edits: [String: Any] {
    var fields = [String: Any]()
    if changed { fields["Paid"] = properties["Paid"] }
    if timeChanged == true { fields["Date"] = properties["Date"] }
    return fields
  }
  var due: Date?
  var amount: Double?
  var pay: Double { amount ?? estimate }
  var pending: Bool { local || changed || timeChanged == true }
  func matches(_ other: Shift) -> Bool {
    title == other.title && start == other.start && end == other.end
  }
  var name = ""
  var start: Date
  var end: Date
  var paid = false
  var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
  var estimate: Double { Double(min(minutes, 480)) / 24 + Double(max(0, minutes - 480)) / 12 }
  var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  var valid: Bool { (1...2000).contains(title.utf16.count) && minutes > 0 }
  var properties: [String: Any] {
    let iso = ISO8601DateFormatter()
    iso.timeZone = TimeZone(identifier: "Asia/Bahrain")
    return [
      "Name": ["title": [["text": ["content": title]]]],
      "Date": ["date": ["start": iso.string(from: start), "end": iso.string(from: end)]],
      "Paid": ["status": ["name": paid ? "Paid" : "Not Paid"]],
    ]
  }
}

enum Vault {
  static let key: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "com.lui35.MarshalTracker", kSecAttrAccount as String: "Notion",
  ]
  static func load() -> String {
    var query = key
    query[kSecReturnData as String] = true
    var value: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
      let data = value as? Data
    else { return "" }
    return String(decoding: data, as: UTF8.self)
  }
  static func save(_ token: String) throws {
    if token.isEmpty {
      let code = SecItemDelete(key as CFDictionary)
      guard code == errSecSuccess || code == errSecItemNotFound else {
        throw Issue("Couldn’t remove the key.")
      }
      return
    }
    let attrs: [String: Any] = [
      kSecValueData as String: Data(token.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var result = SecItemUpdate(key as CFDictionary, attrs as CFDictionary)
    if result == errSecItemNotFound {
      result = SecItemAdd(key.merging(attrs) { _, v in v } as CFDictionary, nil)
    }
    if result != errSecSuccess { throw Issue("Couldn’t save to Keychain.") }
  }
}

struct Issue: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

struct Record: Decodable, Identifiable {
  struct Fields: Decodable {
    struct Part: Decodable { let plain_text: String }
    struct Status: Decodable { let name: String }
    struct Range: Decodable {
      let start: String
      let end: String?
    }
    struct Formula: Decodable {
      let number: Double?
      let date: Range?
    }
    struct Field: Decodable {
      let title: [Part]?
      let status: Status?
      let formula: Formula?
      let date: Range?
    }
    let Name, Date, Paid: Field
    let amount, due: Field
    enum CodingKeys: String, CodingKey {
      case Name, Date, Paid
      case amount = "To Pay"
      case due = "To Be Paid At"
    }
  }
  let id: String
  let properties: Fields
  var name: String { properties.Name.title?.map(\.plain_text).joined() ?? "" }
  var paid: Bool { properties.Paid.status?.name == "Paid" }
  func shift() throws -> Shift {
    guard let start = stamp(properties.Date.date?.start) else {
      throw Issue("An event is missing its date in Notion. Check Records.")
    }
    let end = stamp(properties.Date.date?.end) ?? start
    return Shift(
      id: id, local: false, due: stamp(properties.due.formula?.date?.start),
      amount: properties.amount.formula?.number, name: name, start: start, end: end, paid: paid)
  }
}

protocol Service {
  func fetch() async throws -> [Shift]
  func add(_ shift: Shift) async throws -> String
  func update(_ row: Shift) async throws
  func trash(_ id: String) async throws
}

struct Notion: Service {
  let token: String
  let source: String
  struct Results: Decodable {
    let results: [Record]
    let next_cursor: String?
  }
  struct Created: Decodable { let id: String }
  func fetch() async throws -> [Shift] {
    var all = [Shift]()
    var params: [String: Any] = [
      "page_size": 100, "filter": ["property": "Date", "date": ["is_not_empty": true]],
    ]
    repeat {
      let data = try await send("data_sources/\(source)/query", params)
      let page = try JSONDecoder().decode(Results.self, from: data)
      all += try page.results.map { try $0.shift() }
      guard let next = page.next_cursor else { return all }
      params["start_cursor"] = next
      try await Task.sleep(for: .milliseconds(350))
    } while true
  }
  func add(_ shift: Shift) async throws -> String {
    guard shift.valid else { throw Issue("Check the event name and times.") }
    let data = try await send(
      "pages",
      [
        "parent": ["type": "data_source_id", "data_source_id": source],
        "properties": shift.properties,
      ])
    return try JSONDecoder().decode(Created.self, from: data).id
  }
  func update(_ row: Shift) async throws {
    _ = try await send(
      "pages/\(row.id)",
      ["properties": row.edits],
      method: "PATCH")
  }
  func trash(_ id: String) async throws {
    _ = try await send("pages/\(id)", ["in_trash": true], method: "PATCH")
  }
  private func send(_ path: String, _ body: [String: Any], method: String = "POST") async throws
    -> Data
  {
    var request = URLRequest(url: URL(string: "https://api.notion.com/v1/" + path)!)
    request.timeoutInterval = 20
    request.httpMethod = method
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    request.setValue("2025-09-03", forHTTPHeaderField: "Notion-Version")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    let (data, response) = try await URLSession.shared.data(for: request)
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200, 201: return data
    case 401: throw Issue("Check your Notion connection secret.")
    case 403, 404:
      throw Issue(
        "Give your connection access to your event database and enable read, insert and update permissions."
      )
    case 429: throw Issue("Notion is busy. Try again in a minute.")
    default:
      throw Issue(
        "Notion couldn’t complete the request. Check the Records fields and your connection.")
    }
  }
}
