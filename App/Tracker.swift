import Charts
import SwiftUI

func pair(_ light: Int, _ dark: Int) -> Color {
  Color(
    uiColor: UIColor { traits in
      let v = traits.userInterfaceStyle == .dark ? dark : light
      return UIColor(
        red: CGFloat(v >> 16) / 255, green: CGFloat((v >> 8) & 255) / 255,
        blue: CGFloat(v & 255) / 255, alpha: 1)
    })
}
let ocean = pair(0x00756e, 0x39ebd4)
let ink = pair(0x091c36, 0xf3f8ff)
let paper = pair(0xfafcfd, 0x061523)
let panel = pair(0xffffff, 0x102536)
let aqua = pair(0xd9f7f3, 0x054347)
func money(_ amount: Double) -> String { String(format: "BHD %.3f", amount) }
func hours(_ minutes: Int) -> String {
  "\(minutes/60)h" + (minutes % 60 == 0 ? "" : " \(minutes%60)m")
}
func day(_ date: Date, _ format: String = "d MMM yyyy") -> String {
  let f = DateFormatter()
  f.locale = Locale(identifier: "en_GB")
  f.timeZone = zone
  f.dateFormat = format
  return f.string(from: date)
}
let paidColor = pair(0x067047, 0x40e4a0)
let unpaidColor = pair(0xb23b0b, 0xffab62)
struct PaymentBadge: View {
  let paid: Bool
  var body: some View {
    Label(paid ? "Paid" : "Unpaid", systemImage: paid ? "checkmark.circle.fill" : "clock.fill")
      .font(.caption.bold()).padding(.horizontal, 9).padding(.vertical, 6)
      .foregroundStyle(pair(0xffffff, 0x041823))
      .background(paid ? paidColor : unpaidColor, in: Capsule()).fixedSize()
  }
}
struct EventLink: View {
  let row: Shift
  var body: some View {
    NavigationLink {
      Detail(id: row.id)
    } label: {
      HStack(spacing: 10) {
        RoundedRectangle(cornerRadius: 2).fill(row.paid ? paidColor : unpaidColor).frame(width: 4)
        VStack(alignment: .leading, spacing: 5) {
          Text(row.title).font(.headline)
          Text(day(row.start)).font(.caption).foregroundStyle(.secondary)
          Text(money(row.pay)).font(.subheadline.bold()).monospacedDigit()
        }
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 5) {
          PaymentBadge(paid: row.paid)
          if row.pending { Label("Pending sync", systemImage: "icloud").font(.caption2) }
        }
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
      }.card()
    }.buttonStyle(.plain)
  }
}
extension View {
  func card(_ color: Color = panel) -> some View {
    padding(17).frame(maxWidth: .infinity, alignment: .leading).background(
      color, in: RoundedRectangle(cornerRadius: 18)
    )
    .overlay(RoundedRectangle(cornerRadius: 18).stroke(ink.opacity(0.09)))
  }
  func primary() -> some View {
    font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 54).foregroundStyle(
      pair(0xffffff, 0x03212c)
    ).background(ocean, in: RoundedRectangle(cornerRadius: 14))
  }
}
@main struct Tracker: App {
  @StateObject private var store = Store()
  @AppStorage("theme") var theme = "System"
  @Environment(\.scenePhase) var phase
  var body: some Scene {
    WindowGroup {
      Root().environmentObject(store).environment(\.timeZone, zone).tint(ocean)
        .preferredColorScheme(theme == "System" ? nil : theme == "Dark" ? .dark : .light)
        .onChange(of: phase, initial: true) { _, p in
          if p == .active { Task { await store.sync() } }
        }
    }
  }
}

struct Root: View {
  @EnvironmentObject var store: Store
  @State var tab = 0
  @State var add = false
  @State var query = ""
  @State var filter = "All"
  var body: some View {
    TabView(selection: $tab) {
      screen(false).tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
      screen(true).searchable(text: $query, prompt: "Find an event").tabItem {
        Label("Events", systemImage: "calendar")
      }.tag(1)
      Stats().tabItem { Label("Stats", systemImage: "chart.bar.fill") }.tag(2)
      SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
    }
    .sheet(isPresented: $add) { EventEntry() }
  }
  func screen(_ all: Bool) -> some View {
    NavigationStack {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 18) {
          if !all {
            Label("Marshal Tracker", systemImage: "flag.checkered").font(.title.bold()).padding(
              .top, 6)
            Balance(rows: store.rows)
          }
          Button {
            add = true
          } label: {
            Label("Add event", systemImage: "plus").primary()
          }
          if store.busy {
            ProgressView("Syncing with Notion…")
          } else if !store.error.isEmpty {
            Button {
              Task { await store.sync() }
            } label: {
              Label(store.error + " Tap to retry.", systemImage: "arrow.clockwise").font(
                .subheadline)
            }
          } else if !store.connected {
            if !all {
              NavigationLink {
                NotionGuide()
              } label: {
                Label("Set up your Notion table", systemImage: "book").font(.headline).frame(
                  minHeight: 44)
              }
            }
            Button {
              tab = 3
            } label: {
              Label("Connect Notion to sync events", systemImage: "icloud").font(
                .subheadline.bold()
              ).frame(minHeight: 44)
            }
          }
          if all {
            Picker("Payment", selection: $filter) {
              ForEach(["All", "Unpaid", "Paid", "Pending"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented)
          } else {
            HStack {
              Text("Recent events").font(.title3.bold())
              Spacer()
              Button("See all") { tab = 1 }.font(.subheadline.bold())
            }
          }
          let list =
            all
            ? store.rows.filter {
              (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
                && (filter == "All"
                  || (filter == "Pending" ? $0.pending : $0.paid == (filter == "Paid")))
            } : Array(store.rows.prefix(5))
          if list.isEmpty {
            ContentUnavailableView(
              all ? "No matching events" : "No events yet", systemImage: "calendar",
              description: Text(
                all
                  ? "Try another filter or add an event."
                  : "Add your first shift or connect Notion in Settings."))
          } else {
            ForEach(list) { row in EventLink(row: row) }
          }
        }.padding(18)
      }.background(paper).foregroundStyle(ink).refreshable { await store.sync() }
        .navigationTitle(all ? "Events" : "").navigationBarTitleDisplayMode(.inline).toolbar(
          all ? .visible : .hidden, for: .navigationBar)
    }
  }
}
struct Balance: View {
  let rows: [Shift]
  var body: some View {
    let next = rows.nextPayment(asOf: Date())
    VStack(alignment: .leading, spacing: 6) {
      Text("Outstanding").font(.title3.bold())
      Text(money(rows.filter { !$0.paid }.sum)).font(.system(size: 37, weight: .bold))
        .minimumScaleFactor(0.6).lineLimit(1)
      Rectangle().fill(ocean.opacity(0.4)).frame(width: 148, height: 1).padding(.vertical, 8)
      Text("Expected payment").font(.subheadline.weight(.medium))
      if let next {
        NavigationLink {
          PaymentDetail(month: next)
        } label: {
          VStack(alignment: .leading, spacing: 4) {
            Label(day(next, "MMM yyyy"), systemImage: "chevron.right.circle").font(.title3.bold())
            Text(money(rows.payments[next, default: []].sum)).font(.subheadline.bold())
          }
        }.buttonStyle(.plain)
      } else {
        Text("No upcoming month").font(.subheadline.bold())
      }
    }.padding(20).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading)
      .background(alignment: .bottomTrailing) {
        GeometryReader { g in
          let w = g.size.width
          let h = g.size.height
          let line = Path { p in
            p.move(to: CGPoint(x: w * 1.1, y: h * 0.12))
            p.addCurve(
              to: CGPoint(x: w * 0.78, y: h * 0.41), control1: CGPoint(x: w * 0.93, y: -10),
              control2: CGPoint(x: w * 0.89, y: h * 0.23))
            p.addCurve(
              to: CGPoint(x: w * 0.82, y: h * 0.51), control1: CGPoint(x: w * 0.66, y: h * 0.57),
              control2: CGPoint(x: w * 0.98, y: h * 0.31))
            p.addCurve(
              to: CGPoint(x: w * 0.09, y: h * 1.02), control1: CGPoint(x: w * 0.36, y: h * 0.59),
              control2: CGPoint(x: w * 0.71, y: h * 0.96))
          }
          line.stroke(Color.teal.opacity(0.7), lineWidth: 6)
          line.stroke(aqua, lineWidth: 2)
          let size = min(w * 0.41, h * 0.55)
          Image("Circuit").resizable().frame(width: size, height: size).position(
            x: w - size / 2, y: h - size / 2)
        }.accessibilityHidden(true)
      }.background(
        LinearGradient(
          colors: [aqua, aqua, ocean.opacity(0.22)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
      ).clipShape(RoundedRectangle(cornerRadius: 20))
  }
}
