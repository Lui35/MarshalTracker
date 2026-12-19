import Charts
import SwiftUI

struct PaymentDetail: View {
  @EnvironmentObject var store: Store
  let month: Date?
  var body: some View {
    let rows = store.completed.payments[month, default: []]
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 12) {
        Text("Expected · " + money(rows.sum)).font(.title2.bold())
        if rows.isEmpty { Text("No unpaid events left here.") }
        ForEach(rows) { row in EventLink(row: row) }
      }.padding(18)
    }.background(paper).foregroundStyle(ink)
      .navigationTitle(month.map { day($0, "MMMM yyyy") } ?? "Awaiting Notion")
      .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
      .refreshable { await store.sync() }
  }
}

struct ExpectedPayments: View {
  let rows: [Shift]
  var body: some View {
    let groups = rows.payments
    let months = groups.keys.compactMap { $0 }.sorted()
    VStack(alignment: .leading, spacing: 12) {
      Text("Expected payments").font(.headline)
      Text("Completed, unpaid events by Notion payment month").font(.caption).foregroundStyle(
        .secondary)
      if groups.isEmpty { Text("No outstanding payments").font(.subheadline) }
      ForEach(months, id: \.self) { month in
        paymentLink(month, groups[month, default: []])
      }
      if let missing = groups[nil] { paymentLink(nil, missing) }
    }.card()
  }
  func paymentLink(_ month: Date?, _ events: [Shift]) -> some View {
    NavigationLink {
      PaymentDetail(month: month)
    } label: {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text(month.map { day($0, "MMMM yyyy") } ?? "Awaiting Notion").font(.subheadline.bold())
          Text(
            (events.count == 1 ? "1 event" : "\(events.count) events")
              + ((month.map { $0 < monthStart(Date()) } ?? false) ? " · Past month" : "")
          ).font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Text(money(events.sum)).font(.subheadline.bold()).monospacedDigit()
        Image(systemName: "chevron.right").font(.caption)
      }.frame(minHeight: 46)
    }.buttonStyle(.plain)
  }
}

struct EarningsPlot: View {
  let rows: [Shift]
  let annual: Bool
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var shown = false
  @State private var selection: String?
  var body: some View {
    let groups =
      annual
      ? rows.byYear : Dictionary(grouping: rows) { calendar.component(.month, from: $0.start) }
    let keys = annual ? groups.keys.sorted() : Array(1...12)
    let names = keys.map { annual ? String($0) : calendar.shortMonthSymbols[$0 - 1] }
    let maxPay = keys.map { groups[$0, default: []].sum }.max() ?? 0
    VStack(alignment: .leading, spacing: 12) {
      Text(annual ? "Yearly earnings · BHD" : "Monthly earnings · BHD").font(.headline)
      if rows.isEmpty {
        Text("Earnings appear when a shift ends.").foregroundStyle(.secondary)
      } else {
        Chart(Array(keys.enumerated()), id: \.element) { i, k in
          let events = groups[k, default: []]
          ForEach([true, false], id: \.self) { paid in
            let amount = events.filter { $0.paid == paid }.sum
            BarMark(
              x: .value("Period", names[i]), y: .value("BHD", shown ? amount : 0),
              width: .ratio(0.65)
            )
            .foregroundStyle(paid ? paidColor : unpaidColor)
            .opacity(selection == nil || selection == names[i] ? 1 : 0.35)
            .accessibilityLabel(names[i] + (paid ? " paid" : " unpaid"))
            .accessibilityValue(money(amount))
          }
        }
        .chartYScale(domain: 0...max(1, maxPay * 1.08))
        .chartXAxis {
          AxisMarks(values: names) { v in
            AxisValueLabel {
              if let s = v.as(String.self) {
                Text(annual ? s : String(s.prefix(1))).font(.caption2)
              }
            }
          }
        }
        .chartXSelection(value: $selection)
        .frame(height: 176)
        .onAppear { withAnimation(reduced ? nil : .easeOut(duration: 0.55)) { shown = true } }
        if let selection, let index = names.firstIndex(of: selection) {
          let selected = groups[keys[index], default: []]
          Text("\(selection) · \(money(selected.sum))").font(.subheadline.bold())
        } else {
          Text("Touch a bar to see its total.").font(.caption).foregroundStyle(.secondary)
        }
      }
    }.card()
  }
}

struct Stats: View {
  @EnvironmentObject var store: Store
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var selectedYear: Int?
  @State private var annual = false
  var body: some View {
    let all = store.completed
    let grouped = all.byYear
    let years = grouped.keys.sorted(by: >)
    let year =
      selectedYear.flatMap { years.contains($0) ? $0 : nil } ?? years.first
      ?? calendar.component(.year, from: Date())
    let rows = annual ? all : grouped[year, default: []]
    let paid = rows.filter(\.paid).sum
    let fraction = rows.sum > 0 ? paid / rows.sum : 0
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          HStack {
            Text("Statistics").font(.largeTitle.bold())
            Spacer()
            if !annual && !years.isEmpty {
              Menu(String(year)) {
                ForEach(years, id: \.self) { y in Button(String(y)) { selectedYear = y } }
              }.font(.headline).frame(minHeight: 44)
            }
          }
          Picker("Earnings by", selection: $annual) {
            Text("Monthly").tag(false)
            Text("Yearly").tag(true)
          }.pickerStyle(.segmented)
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              VStack(alignment: .leading, spacing: 6) {
                Text(annual ? "All years" : "Earned in \(String(year))").font(.headline)
                Text(money(rows.sum)).font(.title.bold()).minimumScaleFactor(0.55).lineLimit(1)
                  .contentTransition(.numericText())
              }
              Spacer()
              ZStack {
                Circle().stroke(
                  rows.sum > 0 ? unpaidColor : Color.secondary.opacity(0.25), lineWidth: 9)
                Circle().trim(from: 0, to: fraction).stroke(paidColor, lineWidth: 9).rotationEffect(
                  .degrees(-90))
                VStack(spacing: 0) {
                  Text(fraction.formatted(.percent.precision(.fractionLength(0)))).font(.headline)
                  Text("Paid").font(.caption2)
                }
              }.frame(width: 76, height: 76).padding(5)
            }
            ForEach([true, false], id: \.self) { isPaid in
              HStack {
                PaymentBadge(paid: isPaid)
                Spacer()
                Text(money(isPaid ? paid : rows.sum - paid)).monospacedDigit().bold()
              }
            }
          }.card(aqua)
          EarningsPlot(rows: rows, annual: annual).id(annual ? "all" : String(year))
          ExpectedPayments(rows: all)
          if annual && !years.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
              Text("By event year").font(.headline)
              ForEach(years, id: \.self) { y in
                Button {
                  selectedYear = y
                  annual = false
                } label: {
                  HStack {
                    Text(String(y))
                    Spacer()
                    Text(money(grouped[y, default: []].sum))
                    Image(systemName: "chevron.right")
                  }.frame(minHeight: 44)
                }.font(.headline)
              }
            }.card()
          }
          VStack(spacing: 12) {
            LabeledContent("Events", value: String(rows.count))
            LabeledContent("Total hours", value: hours(rows.reduce(0) { $0 + $1.minutes }))
            LabeledContent(
              "Overtime", value: hours(rows.reduce(0) { $0 + max(0, $1.minutes - 480) }))
          }.card()
          if all.contains(where: { $0.pending }) {
            Text("Totals include pending changes and estimated pay.").font(.footnote)
          }
        }.padding(18).animation(reduced ? nil : .easeInOut(duration: 0.35), value: annual)
          .animation(reduced ? nil : .easeInOut(duration: 0.35), value: year)
      }.foregroundStyle(ink).background(paper).refreshable { await store.sync() }
    }
  }
}
