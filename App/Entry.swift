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
  @Environment(\.dismiss) private var dismiss
  @State private var confirmDelete = false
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
          LabeledContent(
            "Expected", value: row.due.map { day($0, "MMMM yyyy") } ?? "Awaiting Notion")
          LabeledContent("Status") { PaymentBadge(paid: row.paid) }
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
        Section {
          Button("Delete event", role: .destructive) { confirmDelete = true }.disabled(store.busy)
            .confirmationDialog(
              "Delete “\(row.title)”?", isPresented: $confirmDelete, titleVisibility: .visible
            ) {
              Button(row.local ? "Move to local Trash" : "Move to Notion Trash", role: .destructive)
              {
                Task {
                  do {
                    try await store.remove(row)
                    dismiss()
                  } catch { failure = error.localizedDescription }
                }
              }
              Button("Cancel", role: .cancel) {}
            } message: {
              Text(
                row.local
                  ? "This removes the pending event from your iPhone. Restore it in Settings → Local Trash."
                  : "This moves the event to Trash in Notion for everyone with access. Restore it in Notion and refresh to bring it back."
              )
            }
        }
        if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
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
          NavigationLink {
            NotionGuide()
          } label: {
            Label("Table template and setup", systemImage: "book")
          }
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
            "Create an internal connection with read, insert and update content access. In Notion, open your database as a full page, then use ••• → More → Connections to add it."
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
        if let trash = store.ledger.discarded, !trash.isEmpty {
          Section("Local Trash") {
            ForEach(trash) { row in
              Button {
                do {
                  try store.restore(row)
                  failure = ""
                  Task { await store.sync() }
                } catch { failure = error.localizedDescription }
              } label: {
                Label(
                  "Restore \(row.title) · \(day(row.start))", systemImage: "arrow.uturn.backward")
              }.disabled(store.busy)
            }
          }
        }
        Section("Pay estimate") {
          LabeledContent("First 8 hours", value: "BHD 2.500 / h")
          LabeledContent("Overtime", value: "BHD 5.000 / h")
          Text("Notion supplies final amounts and expected months.").font(.footnote)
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

struct NotionGuide: View {
  @State private var copied = ""
  private let formulas = [
    (
      "Total Hours", #"dateBetween(dateEnd(prop("Date")), dateStart(prop("Date")), "minutes") / 60"#
    ),
    (
      "To Pay",
      #"if(prop("Total Hours") <= 8, prop("Total Hours") * 2.5, 20 + (prop("Total Hours") - 8) * 5)"#
    ),
    (
      "To Be Paid At",
      #"dateAdd(dateAdd(dateSubtract(prop("Date"), date(prop("Date")), "days"), 2, "months"), 1, "days")"#
    ),
  ]

  var body: some View {
    List {
      Section {
        Label("Your event log", systemImage: "flag.checkered").font(.title2.bold())
        Text(
          "You can log shifts offline. To sync, build this table in Notion on a computer. If you already have a matching table, skip to step 3."
        )
      }.listRowBackground(aqua)
      Section("1 · Create a table called Records") {
        LabeledContent("Name", value: "Title")
        LabeledContent("Date", value: "Date")
        Text("Include time and an end date for each shift. Use Bahrain time.").font(.subheadline)
        LabeledContent("Paid", value: "Status")
        Text(
          "Set Not Paid as the default and Paid as the completed status. Match these names exactly."
        ).font(.subheadline)
      }
      Section("2 · Add three Formula properties") {
        Text("Give each property the name below, then paste its formula in the same order.")
        ForEach(formulas, id: \.0) { pair in
          VStack(alignment: .leading, spacing: 8) {
            Text(pair.0).font(.headline)
            Text(pair.1).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            Button {
              UIPasteboard.general.string = pair.1
              copied = pair.0
            } label: {
              Label(
                copied == pair.0 ? "Copied" : "Copy formula",
                systemImage: copied == pair.0 ? "checkmark" : "doc.on.doc"
              )
              .frame(minHeight: 44)
            }.buttonStyle(.borderless).accessibilityLabel("Copy \(pair.0) formula")
          }
        }
        Text(
          "Check your setup with a shift on 10 October from 07:00 to 17:00. Expect 10 hours, BHD 30.000 and an expected payment in December."
        )
        DisclosureGroup("Match the table layout") {
          Text(
            "Arrange columns as Name, Date, To Be Paid At, Paid, To Pay, Total Hours. Sort by Paid ascending, then Date descending."
          )
          Text(
            "Optionally add a calendar using Date and a form called Add New Event with Name and Date required."
          )
        }
      }
      Section("3 · Give access to Records only") {
        Link(
          "Open Notion developer connections",
          destination: URL(string: "https://www.notion.so/my-integrations")!)
        Text(
          "Create a connection in your workspace using API token. Enable read, insert and update content. Choose No user information."
        )
        Text(
          "Open Records as a full page, then choose ••• → More → Connections. Select your connection and confirm. Avoid granting access to the parent page."
        )
      }
      Section("4 · Connect in Settings") {
        Text(
          "In the database menu, open Manage data sources and copy the data source ID. Paste it in Marshal Tracker → Settings. A page or view ID won’t work."
        )
        Text(
          "Copy the API token from Configuration, paste it into Internal connection secret, then tap Connect and sync. Keep the token private. Check Last sync to confirm."
        )
      }
    }.navigationTitle("Notion setup").navigationBarTitleDisplayMode(.inline)
      .toolbar(.visible, for: .navigationBar)
  }
}
