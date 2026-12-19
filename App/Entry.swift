import SwiftUI

struct PaySplit: View {
  let row: Shift
  var body: some View {
    let regular = min(480, row.minutes)
    let overtime = max(0, row.minutes - 480)
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Text("Shift breakdown").font(.headline)
        Spacer()
        Text(hours(row.minutes)).font(.headline.monospacedDigit())
      }
      GeometryReader { g in
        HStack(spacing: 0) {
          ocean.frame(width: g.size.width * CGFloat(regular) / CGFloat(max(1, row.minutes)))
          if overtime > 0 { unpaidColor }
        }.clipShape(Capsule())
      }.frame(height: 9).accessibilityHidden(true)
      HStack {
        component("Regular", regular, ocean)
        Spacer()
        Divider().frame(height: 42)
        Spacer()
        component("Overtime", overtime, unpaidColor)
        Spacer()
      }
    }.card()
  }
  func component(_ title: String, _ minutes: Int, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 6) {
        Circle().fill(color).frame(width: 8, height: 8)
        Text(title).font(.subheadline)
      }
      Text(hours(minutes)).font(.title3.bold()).monospacedDigit()
    }
  }
}

struct EventEntry: View {
  @EnvironmentObject var store: Store
  @Environment(\.dismiss) var dismiss
  let original: Shift?
  @State private var name: String
  @State private var start: Date
  @State private var end: Date
  @State private var failure = ""
  init(original: Shift? = nil) {
    self.original = original
    let morning = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: Date())!
    _name = State(initialValue: original?.name ?? "")
    _start = State(initialValue: original?.start ?? morning)
    _end = State(initialValue: original?.end ?? morning.addingTimeInterval(8 * 3600))
  }
  var item: Shift { Shift(name: name, start: start, end: end) }
  var overnight: Bool { !calendar.isDate(start, inSameDayAs: end) }
  func setDay(_ day: Date, _ time: Date) -> Date {
    calendar.date(
      bySettingHour: calendar.component(.hour, from: time),
      minute: calendar.component(.minute, from: time), second: 0, of: day)!
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if original == nil {
            VStack(alignment: .leading, spacing: 8) {
              Text("Event name").font(.subheadline.bold())
              TextField("e.g. Track Day", text: $name).font(.title3).textInputAutocapitalization(
                .words)
            }.card()
          } else {
            Text(name).font(.title.bold())
          }
          VStack(alignment: .leading, spacing: 16) {
            DatePicker(
              "Event date",
              selection: Binding(
                get: { start },
                set: { value in
                  let days =
                    calendar.dateComponents(
                      [.day], from: calendar.startOfDay(for: start),
                      to: calendar.startOfDay(for: end)
                    ).day ?? 0
                  end = setDay(calendar.date(byAdding: .day, value: days, to: value)!, end)
                  start = setDay(value, start)
                }), displayedComponents: .date
            ).font(.headline)
            Divider()
            HStack {
              timeField("Start", $start)
              Spacer()
              Image(systemName: "arrow.right").foregroundStyle(ocean)
              Spacer()
              timeField("Finish", $end)
            }
            if end <= start || overnight {
              Toggle(
                "Finish the next day",
                isOn: Binding(
                  get: { overnight },
                  set: { on in
                    end = setDay(calendar.date(byAdding: .day, value: on ? 1 : 0, to: start)!, end)
                  }))
            }
            Text("Bahrain time · GMT+3").font(.caption).foregroundStyle(slate)
          }.card()
          if original != nil {
            Text("Extend finish time").font(.headline)
            HStack(spacing: 10) {
              ForEach([15, 30, 60], id: \.self) { mins in
                Button {
                  end = end.addingTimeInterval(Double(mins * 60))
                } label: {
                  Text("+\(mins) min").font(.subheadline.bold()).frame(
                    maxWidth: .infinity, minHeight: 46
                  ).foregroundStyle(ocean).background(aqua, in: RoundedRectangle(cornerRadius: 14))
                }
              }
            }
          }
          if item.minutes > 0 {
            PaySplit(row: item)
            HStack {
              Text("Estimated pay").font(.headline)
              Spacer()
              Text(money(item.estimate)).font(.title3.bold()).monospacedDigit()
            }.card(aqua)
          } else {
            Text("Choose a later finish or enable the next day.").foregroundStyle(.red)
          }
          if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
        }.padding(18)
      }.scrollDismissesKeyboard(.interactively).background(paper).foregroundStyle(ink)
        .safeAreaInset(edge: .bottom) {
          Button {
            do {
              if let original {
                try store.editTimes(original.id, start: start, end: end)
              } else {
                try store.save(item)
              }
              dismiss()
              Task { await store.sync() }
            } catch { failure = error.localizedDescription }
          } label: {
            Text(original == nil ? "Save event" : "Save changes").primary().opacity(
              item.valid ? 1 : 0.5)
          }
          .disabled(!item.valid).padding(.horizontal, 18).padding(.vertical, 8).background(paper)
        }
        .navigationTitle(original == nil ? "New event" : "Edit times")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
  }
  func timeField(_ label: String, _ binding: Binding<Date>) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(label).font(.subheadline.weight(.medium))
      DatePicker(label, selection: binding, displayedComponents: .hourAndMinute).labelsHidden()
    }
  }
}

struct Detail: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject var store: Store
  let id: String
  @State private var confirmDelete = false
  @State private var editing: Shift?
  @State private var failure = ""
  var body: some View {
    ScrollView {
      if let row = store.current(id) {
        let finished = row.finished(at: store.now)
        VStack(alignment: .leading, spacing: 16) {
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              Label(day(row.start, "EEE, d MMM yyyy"), systemImage: "flag.checkered").font(
                .subheadline.bold())
              Spacer()
              ShiftBadge(row: row)
            }
            Text(row.title).font(.title.bold())
            Divider().padding(.vertical, 3)
            Text(finished && row.amount != nil ? "Event pay" : "Estimated pay").font(
              .subheadline.weight(.medium))
            Text(money(row.pay)).font(.largeTitle.bold()).monospacedDigit().minimumScaleFactor(0.6)
              .lineLimit(1)
            if let due = row.due, !row.paid {
              Text("Expected in " + day(due, "MMMM yyyy")).font(.subheadline)
            }
          }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .bottomTrailing) {
              Image("Circuit").resizable().scaledToFit().frame(width: 108, height: 108).opacity(
                0.34
              ).accessibilityHidden(true)
            }.background(finished ? aqua : pair(0xe8edf1, 0x273440)).clipShape(
              RoundedRectangle(cornerRadius: 22))
          VStack(spacing: 18) {
            HStack {
              time("Start", row.start)
              Spacer()
              Image(systemName: "arrow.right").foregroundStyle(ocean)
              Spacer()
              time("Finish", row.end)
            }
            Button {
              editing = row
            } label: {
              Label("Edit times", systemImage: "clock.arrow.2.circlepath").primary()
            }
          }.card()
          PaySplit(row: row)
          if finished || row.paid {
            Button {
              do {
                try store.toggle(row)
                Task { await store.sync() }
              } catch { failure = error.localizedDescription }
            } label: {
              Label(
                row.paid ? "Mark as unpaid" : "Mark as paid",
                systemImage: row.paid ? "arrow.uturn.backward" : "checkmark.circle.fill"
              ).font(.headline).frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(ocean)
                .background(aqua, in: RoundedRectangle(cornerRadius: 14))
            }
          }
          HStack {
            if !row.local,
              let url = URL(
                string: "https://www.notion.so/" + row.id.replacingOccurrences(of: "-", with: ""))
            {
              Link(destination: url) { Label("Notion", systemImage: "arrow.up.right.square") }
            }
            Spacer()
            Button("Delete event", role: .destructive) { confirmDelete = true }.foregroundStyle(
              .red
            ).disabled(store.busy)
              .confirmationDialog(
                "Delete “\(row.title)”?", isPresented: $confirmDelete, titleVisibility: .visible
              ) {
                Button(
                  row.local ? "Move to local Trash" : "Move to Notion Trash", role: .destructive
                ) {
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
                    ? "Restore this pending event in Settings → Local Trash."
                    : "This moves the event to Notion Trash for everyone with access. Restore it in Notion and refresh to bring it back."
                )
              }
          }.frame(minHeight: 44).font(.subheadline.bold()).tint(ocean)
          if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
        }.padding(18)
      } else {
        Text("This event is no longer available.")
      }
    }.background(paper).foregroundStyle(ink)
      .navigationTitle("Event details").navigationBarTitleDisplayMode(.inline).toolbar(
        .visible, for: .navigationBar
      )
      .toolbar { ToolbarItem(placement: .topBarTrailing) { SyncIcon() } }
      .sheet(item: $editing) { row in EventEntry(original: row) }
  }
  func time(_ title: String, _ date: Date) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.caption.bold()).foregroundStyle(slate)
      Text(day(date, "HH:mm")).font(.system(.title, design: .rounded, weight: .bold))
        .monospacedDigit()
      Text(day(date, "d MMM")).font(.caption)
    }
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
