import SwiftUI
import UIKit

struct HistoryView: View {
    let cars: [Vehicle]
    let fuelOnly: Bool
    let showTitle: Bool
    let prefs: Preferences
    let select: (UUID, UUID) -> Void
    var add: ((UUID) -> Void)?
    @State private var query = ""
    @State private var chosenCar: UUID?
    @State private var year: Int?
    @State private var item: String?

    private var all: [HistoryEntry] {
        self.cars.filter { self.chosenCar == nil || self.chosenCar == $0.id }
            .flatMap { car in car.timeline.filter { self.fuelOnly ? $0.isFuel : true }.map { HistoryEntry(car: car, entry: $0) } }
            .sorted { $0.entry.date > $1.entry.date }
    }
    private var results: [HistoryEntry] {
        self.all.filter { pair in
            let entry = pair.entry
            let candidate = [entry.title(self.prefs.volume), entry.note, entry.receiptLocation, pair.car.displayName].joined(separator: " ")
            return (self.year == nil || self.year == Calendar.current.component(.year, from: entry.date))
                && (self.item == nil || entry.items.contains { $0.label == self.item })
                && (self.query.isEmpty || candidate.localizedStandardContains(self.query))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if self.showTitle { PageTitle(title: L.t(self.fuelOnly ? "tab.fuel" : "history.title")) }
                if let car = self.cars.first, let add = self.add {
                    Primary(title: L.t(self.fuelOnly ? "log.addFuel" : "action.log"), id: "history-add", symbol: "plus") {
                        add(self.chosenCar ?? car.id)
                    }
                }
                TextField(L.t("history.search"), text: self.$query)
                    .padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("history-search")
                self.filters
                if self.results.isEmpty {
                    EmptyCard(title: L.t("history.empty"), art: self.fuelOnly ? "fuel" : "emptyManual")
                } else {
                    let rates = Dictionary(uniqueKeysWithValues: self.cars.map { ($0.id, FuelStats.rates($0, economy: self.prefs.economy)) })
                    LazyVStack(spacing: 0) {
                        ForEach(self.results) { pair in
                            Button { self.select(pair.car.id, pair.entry.id) } label: {
                                ReceiptRow(entry: pair.entry, prefs: self.prefs,
                                           carName: self.cars.count > 1 ? pair.car.displayName : nil,
                                           economy: (rates[pair.car.id]?[pair.entry.id]).map { Units.number($0) + " " + self.prefs.economy.label })
                            }.buttonStyle(.plain).accessibilityIdentifier("history-entry-" + pair.entry.id.uuidString)
                            Divider()
                        }
                    }.padding(.horizontal, 12).card()
                }
            }.padding(.horizontal, 18).padding(.vertical, 8)
        }.scrollDismissesKeyboard(.interactively).screen("history-screen")
    }

    private var filters: some View {
        let years = Set(self.all.map { Calendar.current.component(.year, from: $0.entry.date) }).sorted(by: >)
        let items = Set(self.all.flatMap { $0.entry.items.map(\.label) }).sorted()
        return HStack(spacing: 4) {
            if self.cars.count > 1 {
                Picker(selection: self.$chosenCar) {
                    Text(L.t("history.all")).tag(UUID?.none)
                    ForEach(self.cars) { car in Text(car.displayName).tag(Optional(car.id)) }
                } label: { Text(L.t("vehicle.single")) }.accessibilityIdentifier("history-vehicle")
            }
            Picker(selection: self.$year) {
                Text(L.t("history.allYears")).tag(Int?.none)
                ForEach(years, id: \.self) { year in Text(String(year)).tag(Optional(year)) }
            } label: { Text(L.t("vehicle.year")) }.accessibilityIdentifier("history-year")
            if !self.fuelOnly {
                Picker(selection: self.$item) {
                    Text(L.t("history.allItems")).tag(String?.none)
                    ForEach(items, id: \.self) { item in Text(item).tag(Optional(item)) }
                } label: { Text(L.t("tasks.title")) }.accessibilityIdentifier("history-item")
            }
        }.padding(.vertical, 4)
    }
}

private struct HistoryEntry: Identifiable {
    let car: Vehicle
    let entry: LogEntry
    var id: UUID { entry.id }
}

struct DetailView: View {
    @Environment(\.dismiss) private var dismiss
    let entry: LogEntry
    let car: Vehicle
    let prefs: Preferences

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageTitle(title: self.car.displayName, symbol: "xmark", actionLabel: L.t("action.close"),
                          actionID: "detail-close") { self.dismiss() }
                Receipt {
                    ReceiptRow(entry: self.entry, prefs: self.prefs,
                               economy: FuelStats.text(self.entry, in: self.car, prefs: self.prefs))
                }
                if !self.entry.note.isEmpty { Text(self.entry.note).padding(12).card() }
                if !self.entry.photos.isEmpty {
                    Text(L.t("log.receipt")).font(.headline)
                    ForEach(self.entry.photos.indices, id: \.self) { index in
                        if let image = UIImage(data: self.entry.photos[index]) {
                            Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                                .accessibilityLabel(L.t("log.receipt"))
                        }
                    }
                }
            }.padding(18)
        }.background(Theme.paper.ignoresSafeArea()).screen("detail-screen")
    }
}
