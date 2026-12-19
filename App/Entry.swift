import SwiftUI

struct EventEntry: View {
  @EnvironmentObject var store: Store
  @Environment(\.dismiss) var dismiss
  @State var name = ""
  @State var date = Date()
  @State var start = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: Date())!
  @State var end = calendar.date(bySettingHour: 15, minute: 0, second: 0, of: Date())!
  @State var overnight = false
  @State var failure = ""
  func combine(_ time: Date) -> Date {
    calendar.date(
      bySettingHour: calendar.component(.hour, from: time),
      minute: calendar.component(.minute, from: time), second: 0, of: date)!
  }
  var item: Shift {
    let finish = combine(end)
    return Shift(
      name: name, start: combine(start),
      end: overnight ? calendar.date(byAdding: .day, value: 1, to: finish)! : finish)
  }
  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Event name", text: $name).textInputAutocapitalization(.words)
          DatePicker("Event date", selection: $date, displayedComponents: .date)
          DatePicker("Start time", selection: $start, displayedComponents: .hourAndMinute)
          DatePicker("End time", selection: $end, displayedComponents: .hourAndMinute)
          if end <= start || overnight { Toggle("Ends the next day", isOn: $overnight) }
        } footer: {
          Text("Bahrain time (GMT+3)")
        }
        if item.minutes > 0 {
          Section {
            LabeledContent("Regular", value: hours(min(480, item.minutes)))
            LabeledContent("Overtime", value: hours(max(0, item.minutes - 480)))
            LabeledContent("Estimated pay", value: money(item.estimate)).font(.headline)
              .foregroundStyle(ocean)
          }.listRowBackground(aqua)
        } else {
          Text("Choose a later end time or enable the next day.").foregroundStyle(.red)
        }
        Section {
          Button {
            do {
              try store.save(item)
              dismiss()
              Task { await store.sync() }
            } catch { failure = error.localizedDescription }
          } label: {
            Text(store.busy ? "Syncing…" : "Save event").primary().opacity(item.valid ? 1 : 0.5)
          }
          .disabled(!item.valid || store.busy).listRowInsets(EdgeInsets()).listRowBackground(
            Color.clear)
        } header: {
          if !failure.isEmpty { Text(failure).foregroundStyle(.red).textCase(nil) }
        } footer: {
          Label(
            "Saved on this iPhone first. Pending events sync when you reopen online with Notion connected.",
            systemImage: "icloud"
          ).textCase(nil)
        }
      }.navigationTitle("New event").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
  }
}

struct Detail: View {
  @EnvironmentObject var store: Store
  let id: String
  @State var failure = ""
  var body: some View {
    Form {
      if let row = store.rows.first(where: { $0.id == id || $0.previousID == id }) {
        Section {
          Text(row.title).font(.title2.bold())
          LabeledContent("Start", value: day(row.start, "d MMM yyyy · HH:mm"))
          LabeledContent("End", value: day(row.end, "d MMM yyyy · HH:mm"))
          LabeledContent("Regular", value: hours(min(480, row.minutes)))
          LabeledContent("Overtime", value: hours(max(0, row.minutes - 480)))
        }
        Section {
          LabeledContent(row.amount == nil ? "Estimated pay" : "Pay", value: money(row.pay)).font(
            .headline)
          LabeledContent("Expected", value: row.due.map { day($0) } ?? "Awaiting Notion")
          LabeledContent("Status", value: row.paid ? "Paid" : "Unpaid")
          if row.pending { Label("Pending sync", systemImage: "icloud") }
          Button(row.paid ? "Mark as unpaid" : "Mark as paid") {
            do {
              try store.toggle(row)
              Task { await store.sync() }
            } catch { failure = error.localizedDescription }
          }.disabled(store.busy)
          if !row.local,
            let url = URL(
              string: "https://www.notion.so/" + row.id.replacingOccurrences(of: "-", with: ""))
          {
            Link("Open in Notion", destination: url)
          }
        }
        if !failure.isEmpty { Text(failure) }
      } else {
        Text("Events refreshed. Return to the list for the latest record.")
      }
    }.navigationTitle("Event details").navigationBarTitleDisplayMode(.inline)
  }
}

struct SettingsView: View {
  @State private var source = UserDefaults.standard.string(forKey: "sourceID") ?? ""
  @EnvironmentObject var store: Store
  @AppStorage("theme") var theme = "System"
  @State var key = ""
  @State var failure = ""
  @State var confirm = false
  var body: some View {
    NavigationStack {
      Form {
        Section("Appearance") {
          Picker("Theme", selection: $theme) {
            ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
          }.pickerStyle(.segmented)
        }
        Section {
          Label("Event records", systemImage: "tablecells")
          if let date = store.ledger.lastSync {
            LabeledContent("Last sync", value: day(date, "d MMM · HH:mm"))
          }
          LabeledContent("Pending changes", value: String(store.rows.filter(\.pending).count))
          if store.busy {
            ProgressView("Syncing…")
          } else if store.connected {
            Button("Sync now") { Task { await store.sync() } }
            Button("Disconnect", role: .destructive) { confirm = true }
          }
          if !store.error.isEmpty { Text(store.error).font(.footnote).foregroundStyle(.red) }
        } header: {
          Text("Notion")
        }
        Section {
          Link(
            "Manage Notion connections",
            destination: URL(string: "https://www.notion.so/my-integrations")!)
          Text(
            "Create an internal connection with read, insert and update content access. In Notion, open your database, then use ••• → Connections to add it."
          ).font(.subheadline)
          TextField("Notion data source ID", text: $source).autocorrectionDisabled()
            .textInputAutocapitalization(.never)
          SecureField("Internal connection secret", text: $key).autocorrectionDisabled()
            .textInputAutocapitalization(.never)
          Button(store.connected ? "Replace key and sync" : "Connect and sync") {
            do {
              try store.connect(key.trimmingCharacters(in: .whitespacesAndNewlines), source: source)
              key = ""
              failure = ""
              Task { await store.sync() }
            } catch { failure = error.localizedDescription }
          }.disabled(store.busy || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
        } footer: {
          Text(
            "The secret is stored in Keychain. Connecting uploads pending events and payment changes to Records."
          )
        }
        Section("Pay estimate") {
          LabeledContent("First 8 hours", value: "BHD 2.500 / h")
          LabeledContent("Overtime", value: "BHD 5.000 / h")
          Text("Notion supplies final amounts and expected dates.").font(.footnote)
        }
      }.navigationTitle("Settings")
        .confirmationDialog(
          "Remove the key? Cached records and pending changes stay on this device.",
          isPresented: $confirm, titleVisibility: .visible
        ) {
          Button("Disconnect", role: .destructive) {
            do { try store.connect("") } catch { failure = error.localizedDescription }
          }
        }
    }
  }
}
