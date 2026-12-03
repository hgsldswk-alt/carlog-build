import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var model: CarStore
    @Environment(\.openURL) private var openURL
    let open: (Modal) -> Void
    let vehicle: (UUID) -> Void
    let settings: () -> Void

    private var item: DueItem? { self.model.due.first }
    private var status: HeroState { DueEngine.state(self.model.cars, item: self.item) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PageTitle(title: L.t("home.title"), symbol: "gearshape", actionLabel: L.t("tab.settings"),
                          actionID: "home-settings", action: self.settings)
                self.hero
                if self.model.denied && self.model.settings.reminders { self.notificationStrip }
                if let first = self.item?.vehicle ?? self.model.cars.first {
                    self.carStrip
                    Primary(title: L.t("action.log"), id: "home-log", symbol: "plus") {
                        self.open(.log(LogRequest(car: first.id)))
                    }.shadow(color: Theme.blue.opacity(0.25), radius: 8, x: 0, y: 4)
                    self.recent
                    if let achievement = self.model.access.queuedMilestones.first {
                        Primary(title: L.t("milestone." + achievement.rawValue), id: "milestone-share", symbol: "square.and.arrow.up", secondary: true) {
                            self.open(.share(first.id, .milestone(achievement)))
                        }
                    }
                }
            }.padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 14)
        }.screen("home-screen")
    }

    private var hero: some View {
        HeroCard(status: self.status, item: self.item, first: self.model.cars.first,
                 multi: self.model.cars.count > 1, units: self.model.settings.distance, add: { self.open(.car(nil)) },
                 templates: { if let first = self.model.cars.first { self.model.applyPresets(car: first.id) } },
                 complete: { if let item = self.item { self.model.quickComplete(item) } },
                 snooze: { if let item = self.item {
                    self.model.act(self.status == .overdue ? ServiceNotifications.skip : ServiceNotifications.tomorrow, on: item)
                 } })
    }

    private var notificationStrip: some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { self.openURL(url) }
        } label: {
            Label(L.t("notifications.denied"), systemImage: "bell.slash")
                .font(.footnote.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 12).background(Theme.line, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("notifications-settings")
    }

    private var carStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(self.model.cars) { car in
                    Button { self.vehicle(car.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            VehicleImage(car: car).frame(height: 62).frame(maxWidth: .infinity)
                                .background(Theme.carGradient, in: RoundedRectangle(cornerRadius: 11))
                                .clipShape(RoundedRectangle(cornerRadius: 11))
                            Text(car.displayName).font(.subheadline.bold()).lineLimit(1)
                            Text(self.model.settings.distance.text(Odometer(car, on: self.model.now).today))
                                .font(.caption).foregroundStyle(Theme.muted)
                            if self.model.cars.count > 1, let next = self.model.due.first(where: { $0.vehicle.id == car.id }) {
                                Text(next.task.label + " · " + next.summary(self.model.settings.distance))
                                    .font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                            }
                        }.padding(8).frame(width: 150).card().contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("home-car-" + car.id.uuidString)
                }
                Button { self.open(.car(nil)) } label: {
                    Image(systemName: "plus").font(.system(size: 24, weight: .light)).foregroundStyle(Theme.accent)
                        .frame(width: 64, height: 100).card().contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(L.t("vehicle.add")).accessibilityIdentifier("home-add-car")
            }.padding(.vertical, 4).padding(.horizontal, 1)
        }.scrollIndicators(.hidden).accessibilityIdentifier("car-strip")
    }

    private var recent: some View {
        let entries = self.model.cars.flatMap { car in car.records.map { (car, $0) } }
            .sorted { $0.1.date > $1.1.date }.prefix(3)
        return VStack(alignment: .leading, spacing: 7) {
            Text(L.t("home.recent")).font(.headline).accessibilityAddTraits(.isHeader)
            if entries.isEmpty {
                EmptyCard(title: L.t("history.empty"), art: "emptyManual")
            } else {
                Receipt {
                    ForEach(Array(entries), id: \.1.id) { car, entry in
                        Button { self.open(.detail(car.id, entry.id)) } label: {
                            ReceiptRow(entry: entry, prefs: self.model.settings,
                                       economy: FuelStats.text(entry, in: car, prefs: self.model.settings))
                        }.buttonStyle(.plain).accessibilityIdentifier("recent-" + entry.id.uuidString)
                        if entry.id != entries.last?.1.id {
                            DashedRule().stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
    }
}

struct VehicleImage: View {
    let car: Vehicle
    var body: some View {
        if let data = self.car.photo, let photo = UIImage(data: data) {
            Image(uiImage: photo).resizable().scaledToFill().accessibilityHidden(true)
        } else {
            ArtImage(name: self.car.illustration).padding(.horizontal, 5)
        }
    }
}

struct HeroCard: View {
    let status: HeroState
    let item: DueItem?
    let first: Vehicle?
    let multi: Bool
    let units: Distance
    let add: () -> Void
    let templates: () -> Void
    let complete: () -> Void
    let snooze: () -> Void

    private var empty: Bool { status == .garage || status == .manual }
    private var colors: [Color] {
        switch status {
        case .normal, .multi: return [Theme.blue, Theme.blueLight]
        case .today: return [Color(rgb: 0xC98A12), Theme.amber]
        case .overdue: return [Color(rgb: 0xA8392A), Theme.brick]
        case .clear: return [Color(rgb: 0x1F7A6E), Theme.teal]
        case .garage, .manual: return [Theme.card, Theme.card]
        }
    }
    private var title: String {
        switch status {
        case .garage: return L.t("vehicle.first")
        case .manual: return first?.displayName ?? L.t("home.title")
        case .clear: return L.t("hero.clear")
        default: return item?.task.label ?? ""
        }
    }
    private var details: String {
        switch status {
        case .garage: return L.t("hero.garageHint")
        case .manual: return L.t("hero.manualHint")
        case .clear:
            guard let item, let date = item.predictedDate else { return L.t("hero.clearHint") }
            return L.t("hero.clearHint") + "\n" + L.f("hero.nextDate", Civil.text(date), item.task.label)
        default:
            let text = item?.summary(units) ?? ""
            return (status == .normal || status == .multi) && item?.kmLeft != nil && item?.dateLeft != nil
                ? text + "\n" + L.t("hero.firstDue") : text
        }
    }
    private var badge: String {
        switch status {
        case .garage: return L.t("hero.empty")
        case .manual: return L.t("hero.noTasks")
        case .clear: return L.t("hero.clearBadge")
        case .normal, .multi: return L.t("hero.next")
        case .today: return L.t("hero.today")
        case .overdue: return L.t("hero.overdue")
        }
    }
    private var art: String {
        switch status {
        case .garage: return "emptyGarage"
        case .manual: return "emptyManual"
        case .clear: return "allgood"
        default: return item?.task.image.rawValue ?? "tools"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .center, spacing: 5) {
                        if !self.empty && self.status != .clear {
                            Image(systemName: "wrench.fill").font(.system(size: 11, weight: .bold))
                                .foregroundStyle(self.status == .overdue ? .white : Theme.yellow)
                                .frame(width: 24, height: 24).background(.white.opacity(0.16), in: Circle())
                                .accessibilityHidden(true)
                        }
                        Text(self.multi && !self.empty ? (self.item?.vehicle.displayName ?? self.badge) + " · " + self.badge : self.badge)
                            .font(.caption.weight(.semibold))
                    }.padding(.horizontal, self.empty ? 7 : 0).padding(.vertical, self.empty ? 4 : 0)
                        .background(self.empty ? Theme.paleBlue : .clear, in: Capsule())
                    Text(self.title).font(.system(size: 23, weight: .heavy)).accessibilityIdentifier("hero-task")
                    Text(self.details).font(.system(size: 14)).accessibilityIdentifier("hero-details")
                }.frame(maxWidth: .infinity, alignment: .leading)
                ArtImage(name: self.art).frame(width: 88, height: 88).frame(width: 106, height: 106)
                    .background(Color(rgb: self.status == .garage ? 0xEEF2FB : 0xFFF6E0),
                                in: RoundedRectangle(cornerRadius: 22))
                    .shadow(color: .black.opacity(0.14), radius: 5, x: 0, y: 3)
            }
            if self.status == .normal || self.status == .multi {
                self.gauge
                HStack {
                    if let task = self.item?.task {
                        Text(L.f("hero.last", Civil.text(task.lastDate), self.units.text(task.lastKM)))
                            .font(.caption)
                    }
                    Spacer(minLength: 2)
                    self.button(L.t("action.complete"), symbol: "checkmark", id: "hero-complete", self.complete)
                }
            } else if self.status == .overdue || self.status == .today {
                HStack(spacing: 7) {
                    self.button(L.t("action.complete"), symbol: "checkmark", id: "hero-complete", self.complete)
                    self.button(L.t(self.status == .today ? "action.tomorrow" : "action.skip"), id: "hero-secondary", self.snooze)
                }
            } else if self.status == .garage {
                self.button(L.t("vehicle.add"), symbol: "plus", id: "hero-add-car", self.add)
            } else if self.status == .manual {
                self.button(L.t("hero.apply"), id: "hero-templates", self.templates)
            }
        }.padding(.horizontal, 16).padding(.vertical, 14)
            .foregroundStyle(self.empty || self.status == .today ? Theme.inkForHero(self.status) : .white)
            .background(LinearGradient(colors: self.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: (self.empty ? Color.black : self.colors[0]).opacity(self.empty ? 0.08 : 0.24),
                    radius: 10, x: 0, y: 5)
            .screen("hero-" + self.status.rawValue)
    }

    private var gauge: some View {
        GeometryReader { proxy in
            VStack(spacing: 2) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(0..<16) { index in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(.white.opacity(index.isMultiple(of: 5) ? 0.82 : 0.45))
                            .frame(width: 2, height: index.isMultiple(of: 5) ? 12 : 8)
                        if index < 15 { Spacer(minLength: 0) }
                    }
                }
                Capsule().fill(.white.opacity(0.18)).overlay(alignment: .leading) {
                    Capsule().fill(Theme.yellow).frame(width: proxy.size.width * CGFloat(self.item?.progress ?? 0))
                }.frame(height: 10)
            }
        }.frame(height: 24).accessibilityHidden(true)
    }

    private func button(_ title: String, symbol: String? = nil, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }.font(.subheadline.bold())
                .padding(.horizontal, 12).frame(minHeight: 44)
                .foregroundStyle(self.empty ? .white : self.colors[0])
                .background(self.empty ? Theme.blue : .white, in: Capsule().inset(by: 2))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }
}

private extension Theme {
    static func inkForHero(_ status: HeroState) -> Color { status == .today ? .black : ink }
}
