import Charts
import SwiftUI

struct MiniSpending: View {
    let entries: [LogEntry]
    let now: Date

    private var months: [Double] {
        let calendar = Calendar.current
        let last = calendar.component(.month, from: self.now)
        let first = max(1, last - 5)
        let grouped = Dictionary(grouping: self.entries) { calendar.component(.month, from: $0.date) }
        return (first...last).map { month in grouped[month, default: []].reduce(0) { $0 + ($1.amount ?? 0) } }
    }

    var body: some View {
        let data = self.months
        let highest = data.max() ?? 0
        HStack(alignment: .bottom, spacing: 9) {
            ForEach(data.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 6)
                    .fill(data[index] == highest && highest > 0 ? Theme.blue
                          : (index == data.count - 1 && data[index] > 0 ? Theme.yellow : Theme.paleBlue))
                    .frame(maxWidth: .infinity).frame(height: highest > 0 ? CGFloat(max(3, 92 * data[index] / highest)) : 3)
            }
        }.frame(height: 96, alignment: .bottom).padding(.top, 6)
            .accessibilityLabel(L.t("stats.months"))
    }
}

struct StatsView: View {
    let car: Vehicle
    let prefs: Preferences
    let fuel: Bool
    let back: () -> Void
    @State private var categoryMode = false
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var fuelMetric: FuelMetric = .economy

    private enum FuelMetric: String, CaseIterable, Identifiable {
        case economy, price, cost
        var id: Self { self }
        var label: String { L.t("stats." + rawValue) }
    }
    private var entries: [LogEntry] {
        self.car.timeline.filter { Calendar.current.component(.year, from: $0.date) == self.year }
    }
    private var yearOptions: [Int] {
        let all = self.car.timeline.map { Calendar.current.component(.year, from: $0.date) }
        return Set(all + [Calendar.current.component(.year, from: .now)]).sorted(by: >)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageTitle(title: L.t(self.fuel ? "stats.economy" : "stats.spending"), symbol: "chevron.left",
                          actionLabel: L.t("action.back"), actionID: "stats-back", action: self.back)
                Picker(selection: self.$year) {
                    ForEach(self.yearOptions, id: \.self) { year in Text(String(year)).tag(year) }
                } label: { Text(L.t("vehicle.year")) }.accessibilityIdentifier("stats-year")
                if self.fuel { self.fuelChart } else { self.costChart }
            }.padding(18)
        }.screen(self.fuel ? "economy-screen" : "cost-screen")
    }

    private var fuelChart: some View {
        let rates = FuelStats.rates(self.car, economy: self.prefs.economy)
        let values = self.entries.filter(\.isFuel).compactMap { entry -> SeriesPoint? in
            let value: Double?
            switch self.fuelMetric {
            case .economy: value = rates[entry.id]
            case .price: value = entry.liters.flatMap { liters in entry.amount.map { $0 * self.prefs.volume.liters / liters } }
            case .cost: value = entry.amount
            }
            return value.map { SeriesPoint(id: entry.id, date: entry.date, value: $0) }
        }.sorted { $0.date < $1.date }
        return VStack(alignment: .leading, spacing: 12) {
            Picker(selection: self.$fuelMetric) {
                ForEach(FuelMetric.allCases) { metric in Text(metric.label).tag(metric) }
            } label: { Text(L.t("stats.economy")) }.pickerStyle(.segmented).accessibilityIdentifier("stats-fuel-metric")
            if !values.isEmpty {
                Text(self.fuelMetric == .economy ? self.prefs.economy.label : self.prefs.currency)
                    .font(.subheadline.weight(.semibold))
                Chart(values) { point in
                    LineMark(x: .value(L.t("log.date"), point.date), y: .value(self.fuelMetric.label, point.value))
                        .foregroundStyle(Theme.blue)
                    PointMark(x: .value(L.t("log.date"), point.date), y: .value(self.fuelMetric.label, point.value))
                        .foregroundStyle(Theme.blue)
                }.frame(height: 200).padding(12).card().accessibilityIdentifier("fuel-chart")
            } else { EmptyCard(title: L.t(self.fuelMetric == .economy ? "stats.twoTanks" : "history.empty"), art: "fuel") }
        }
    }

    private var costChart: some View {
        let amounts = Spending(entries: self.entries)
        let monthly = Dictionary(grouping: self.entries) { Calendar.current.component(.month, from: $0.date) }
        let sorted = monthly.keys.sorted()
        let categories = self.byCategory
        return VStack(alignment: .leading, spacing: 12) {
            Text(L.f("stats.serviceTotal", self.prefs.money(amounts.maintenance))).font(.subheadline)
            Text(L.f("stats.fuelTotal", self.prefs.money(amounts.fuel))).font(.subheadline)
            if let cost = amounts.perKM { Text(L.f("stats.perKM", self.prefs.money(cost))).font(.headline) }
            Picker(selection: self.$categoryMode) {
                Text(L.t("stats.months")).tag(false)
                Text(L.t("stats.categories")).tag(true)
            } label: { Text(L.t("stats.spending")) }.pickerStyle(.segmented).accessibilityIdentifier("stats-cost-group")
            if self.entries.allSatisfy({ $0.amount == nil }) {
                EmptyCard(title: L.t("history.empty"), art: "emptyManual")
            } else if self.categoryMode {
                Chart(categories) { item in
                    BarMark(x: .value(L.t("stats.spending"), item.amount), y: .value(L.t("tasks.title"), item.label))
                        .foregroundStyle(Theme.blue)
                }.frame(height: max(135, CGFloat(categories.count) * 38)).padding(12).card()
                    .accessibilityIdentifier("cost-category-chart")
            } else {
                Chart {
                    ForEach(sorted, id: \.self) { month in
                        let total = Spending(entries: monthly[month, default: []])
                        let label = Calendar.current.shortMonthSymbols[month - 1]
                        BarMark(x: .value(L.t("stats.months"), label), y: .value(L.t("stats.spending"), total.maintenance))
                            .foregroundStyle(Theme.blue)
                        BarMark(x: .value(L.t("stats.months"), label), y: .value(L.t("stats.spending"), total.fuel))
                            .foregroundStyle(Theme.yellow)
                    }
                }.frame(height: 200).padding(12).card().accessibilityIdentifier("cost-month-chart")
            }
        }
    }

    private var byCategory: [CategoryCost] {
        var totals = [String: Double]()
        for record in self.entries {
            guard let amount = record.amount else { continue }
            if record.isFuel {
                totals[L.t("tab.fuel"), default: 0] += amount
            } else {
                let labels = Set(record.items.map(\.label))
                for label in labels { totals[label, default: 0] += amount / Double(labels.count) }
            }
        }
        return totals.map { CategoryCost(label: $0.key, amount: $0.value) }.sorted { $0.amount > $1.amount }
    }
}

private struct CategoryCost: Identifiable {
    let label: String
    let amount: Double
    var id: String { label }
}

private struct SeriesPoint: Identifiable {
    let id: UUID
    let date: Date
    let value: Double
}
