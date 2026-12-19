import Charts
import SwiftUI

struct Stats: View {
  @EnvironmentObject var store: Store
  @State var year = calendar.component(.year, from: Date())
  var years: [Int] {
    Set(
      store.rows.map { calendar.component(.year, from: $0.start) } + [
        year, calendar.component(.year, from: Date()),
      ]
    ).sorted(by: >)
  }
  var body: some View {
    let rows = store.rows.filter { calendar.component(.year, from: $0.start) == year }
    let paid = rows.filter(\.paid).sum
    let today = calendar.startOfDay(for: Date())
    let payments = store.rows.upcoming
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          HStack {
            Text("Statistics").font(.largeTitle.bold())
            Spacer()
            Picker("Year", selection: $year) {
              ForEach(years, id: \.self) { Text(String($0)).tag($0) }
            }.pickerStyle(.menu)
          }
          VStack(alignment: .leading, spacing: 10) {
            Text("Total earned").font(.headline)
            Text(money(rows.sum)).font(.largeTitle.bold()).minimumScaleFactor(0.6).lineLimit(1)
            ProgressView(value: rows.sum > 0 ? paid / rows.sum : 0).tint(ocean).padding(
              .vertical, 6)
            LabeledContent("Paid", value: money(paid))
            LabeledContent("Unpaid", value: money(rows.sum - paid))
          }.card(aqua)
          VStack(alignment: .leading, spacing: 12) {
            Text("Monthly earnings · BHD").font(.headline)
            Chart(1...12, id: \.self) { m in
              let total = rows.filter { calendar.component(.month, from: $0.start) == m }.sum
              BarMark(x: .value("Month", m), y: .value("BHD", total)).foregroundStyle(ocean)
                .cornerRadius(4)
            }.chartXAxis {
              AxisMarks(values: Array(1...12)) { v in
                AxisValueLabel {
                  if let m = v.as(Int.self) { Text(calendar.veryShortMonthSymbols[m - 1]) }
                }
              }
            }.frame(height: 155)
            LabeledContent("Events", value: String(rows.count))
            LabeledContent("Total hours", value: hours(rows.reduce(0) { $0 + $1.minutes }))
            LabeledContent(
              "Overtime", value: hours(rows.reduce(0) { $0 + max(0, $1.minutes - 480) }))
          }.card()
          VStack(alignment: .leading, spacing: 12) {
            Text("Expected payments").font(.headline)
            Text("All unpaid events by Notion due date").font(.caption).foregroundStyle(.secondary)
            if payments.isEmpty { Text("No scheduled payments").font(.subheadline) }
            ForEach(payments, id: \.0) { date, value in
              LabeledContent((date < today ? "Overdue · " : "") + day(date), value: money(value))
                .font(.subheadline.bold())
            }
            let missing = store.rows.filter { !$0.paid && $0.due == nil }
            if !missing.isEmpty { LabeledContent("Awaiting date", value: money(missing.sum)) }
          }.card()
          if store.rows.contains(where: { $0.pending }) {
            Text("Totals include pending changes and estimated pay.").font(.footnote)
          }
        }.padding(18)
      }.foregroundStyle(ink).background(paper).refreshable { await store.sync() }
    }
  }
}
