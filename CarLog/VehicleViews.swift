import SwiftUI
import UIKit

struct VehicleView: View {
    @EnvironmentObject private var model: CarStore
    let car: Vehicle
    let open: (Modal) -> Void
    let serviceCard: () -> Void
    let history: () -> Void
    let back: () -> Void
    let report: () -> Void
    let stats: (Bool) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                self.header
                Button(action: self.serviceCard) {
                    ShopCard(car: self.car, prefs: self.model.settings).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("vehicle-service-card")
                HStack(spacing: 8) {
                    Primary(title: L.t("report.title"), id: "vehicle-report", secondary: true, action: self.report)
                    Primary(title: L.t("stats.spending"), id: "vehicle-cost", secondary: true) { self.stats(false) }
                    Primary(title: L.t("stats.economy"), id: "vehicle-economy", secondary: true) { self.stats(true) }
                }
                self.spending
                VStack(spacing: 0) {
                    VehicleLink(title: L.t("history.title"), icon: "list.bullet.rectangle", id: "vehicle-history", action: self.history)
                    Divider()
                    VehicleLink(title: L.t("tasks.title"), icon: "wrench.and.screwdriver", id: "vehicle-tasks") { self.open(.tasks(self.car.id)) }
                    Divider()
                    VehicleLink(title: L.t("action.log"), icon: "plus", id: "vehicle-log") { self.open(.log(LogRequest(car: self.car.id))) }
                }.padding(.horizontal, 10).card()
            }.padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 14)
        }.screen("vehicle-screen")
    }

    private var header: some View {
        HStack {
            Button(action: self.back) {
                Image(systemName: "chevron.left").fontWeight(.semibold).frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(L.t("action.back")).accessibilityIdentifier("vehicle-back")
            Text(self.car.displayName).font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            Menu {
                Button(L.t("vehicle.edit")) { self.open(.car(self.car.id)) }.accessibilityIdentifier("vehicle-edit")
                Button(L.t("share.annual")) {
                    self.open(self.model.access.unlocked ? .share(self.car.id, .annual) : .paywall)
                }.accessibilityIdentifier("vehicle-share-cost")
                Button(L.t("code.create")) { self.open(.code(.create(self.car.id))) }.accessibilityIdentifier("vehicle-create-code")
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
                    .background(Theme.line, in: Circle()).contentShape(Circle())
            }.accessibilityLabel(L.t("action.options")).accessibilityIdentifier("vehicle-menu")
        }
    }

    private var spending: some View {
        let spending = Spending.thisYear(self.car, now: self.model.now)
        return VStack(alignment: .leading, spacing: 9) {
            Text(L.f("stats.year", String(Calendar.current.component(.year, from: self.model.now)))).font(.headline)
            if self.model.access.unlocked {
                Receipt {
                    MiniSpending(entries: spending.entries, now: self.model.now)
                    HStack {
                        Text(self.model.settings.money(spending.maintenance) + " · " + self.model.settings.money(spending.fuel))
                            .font(.footnote)
                            .accessibilityLabel(L.t("stats.serviceFuel") + " " + self.model.settings.money(spending.maintenance) + " · " + self.model.settings.money(spending.fuel))
                        Spacer()
                        if let cost = spending.perKM {
                            Text(self.model.settings.money(cost) + "/km").font(.footnote.bold())
                        }
                    }.padding(.vertical, 7)
                }
            } else {
                VehicleLink(title: L.t("stats.unlock"), icon: "chart.bar", id: "vehicle-unlock-stats") { self.stats(false) }
                    .padding(.horizontal, 10).card()
            }
        }
    }
}

struct VehicleLink: View {
    let title: String
    let icon: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 10) {
                Image(systemName: self.icon).frame(width: 36, height: 36)
                    .background(Theme.paleBlue, in: RoundedRectangle(cornerRadius: 9))
                Text(self.title).font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.muted)
            }.frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(self.id)
    }
}

struct ShopCard: View {
    let car: Vehicle
    let prefs: Preferences
    var full = false

    private var latest: [ShopHistory] {
        var seen = Set<String>()
        var last = [ShopHistory]()
        for entry in self.car.timeline where !entry.isFuel {
            for item in entry.items {
                let id = item.preset ?? item.label
                if seen.insert(id).inserted {
                    last.append(ShopHistory(id: id, label: item.label, date: entry.date, km: entry.km))
                }
            }
        }
        return last
    }

    var body: some View {
        let latest = self.latest
        VStack(alignment: .leading, spacing: 11) {
            Text(L.t("shop.title")).font(.system(size: self.full ? 20 : 15, weight: .bold))
                .foregroundStyle(Theme.yellow).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                self.spec("vehicle.oil", self.car.oil)
                self.spec("vehicle.capacity", self.car.capacity)
                self.spec("vehicle.filter", self.car.filter)
                self.spec("vehicle.tires", self.car.tires)
                self.spec("vehicle.pressure", self.car.pressure)
                self.spec("vehicle.plate", self.car.plate)
            }
            if !latest.isEmpty {
                if self.full {
                    Text(L.t("shop.recent")).font(.footnote.bold()).foregroundStyle(Theme.yellow)
                    ForEach(latest) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.label).font(.system(size: 17, weight: .semibold))
                            Text(Civil.text(entry.date) + " · " + self.prefs.distance.text(entry.km))
                                .font(.system(size: 15)).foregroundStyle(Theme.yellow)
                        }
                    }
                } else {
                    let recent = latest.prefix(3).map { $0.label + " " + Civil.text($0.date) }.joined(separator: " · ")
                    Text(L.t("shop.recent") + " · " + recent).font(.footnote)
                }
            }
            let inspectionDates = self.car.tasks.filter { ["shaken", "inspection", "japan12"].contains($0.preset ?? "") }
            ForEach(inspectionDates) { task in
                if let date = task.upcomingDate {
                    Text(task.label + " · " + Civil.text(date)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.yellow)
                }
            }
            if let date = self.car.insurance {
                Text(L.t("vehicle.insurance") + " · " + Civil.text(date)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.yellow)
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white).background(Theme.spec, in: RoundedRectangle(cornerRadius: 22))
    }

    private func spec(_ key: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.t(key)).font(.system(size: self.full ? 14 : 11)).foregroundStyle(.white.opacity(0.86))
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: self.full ? 24 : 19, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
        }.padding(10).frame(maxWidth: .infinity, minHeight: self.full ? 70 : 51, alignment: .leading)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct ShopHistory: Identifiable {
    let id: String
    let label: String
    let date: Date
    let km: Double
}

struct ShopFullScreen: View {
    @Environment(\.dismiss) private var dismiss
    let car: Vehicle
    let prefs: Preferences

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                PageTitle(title: self.car.displayName, symbol: "xmark", actionLabel: L.t("action.close"),
                          actionID: "shop-close") { self.dismiss() }
                ShopCard(car: self.car, prefs: self.prefs, full: true)
            }.padding(18)
        }.background(Theme.paper.ignoresSafeArea()).screen("shop-screen")
    }
}
