import StoreKit
import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
@main
struct CarLogApp: App {
    @StateObject private var model = CarStore()
    var body: some Scene {
        WindowGroup { RootView().environmentObject(self.model) }
    }
}

enum MainTab: String, CaseIterable {
    case home, records, fuel, settings
    var label: String { L.t("tab." + rawValue) }
    var icon: String {
        switch self {
        case .home: return "circle.inset.filled"
        case .records: return "list.bullet.rectangle"
        case .fuel: return "fuelpump"
        case .settings: return "gearshape"
        }
    }
}

enum MainPage: Equatable {
    case vehicle(UUID), report(UUID), stats(UUID, Bool), history(UUID)
}

enum Modal: Identifiable {
    case log(LogRequest), car(UUID?), paywall, tasks(UUID), detail(UUID, UUID), code(BackupIntent), share(UUID, ShareKind), importBackup(URL)

    var id: String {
        switch self {
        case .log(let request): return "log-" + request.id.uuidString
        case .car(let id): return "car-" + (id?.uuidString ?? "new")
        case .paywall: return "paywall"
        case .tasks(let id): return "tasks-" + id.uuidString
        case .detail(let car, let record): return car.uuidString + record.uuidString
        case .code: return "code"
        case .share: return "share"
        case .importBackup: return "importBackup"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: CarStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.requestReview) private var requestReview
    @State private var tab: MainTab = .home
    @State private var page: MainPage?
    @State private var modal: Modal?
    @State private var pdf: ReportPacket?
    @State private var shop: Vehicle?
    @State private var didForcePaywall = false

    var body: some View {
        VStack(spacing: 0) {
            if !self.model.available {
                VStack(spacing: 16) {
                    EmptyCard(title: L.t("error.load"), art: "emptyManual")
                    Primary(title: L.t("action.retry"), id: "retry-store", symbol: "arrow.clockwise") { self.model.load() }
                }.padding(18).frame(maxHeight: .infinity)
            } else {
                self.content.frame(maxHeight: .infinity)
                self.tabBar
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .tint(Theme.blue)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let message = self.model.message {
                HStack {
                    Text(message).font(.footnote)
                    Spacer()
                    Button { self.model.message = nil } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel(L.t("action.close")).accessibilityIdentifier("dismiss-message")
                }.padding(.leading, 16).background(Theme.card)
            }
        }
        .sheet(item: self.$modal) { self.sheet(for: $0) }
        .fullScreenCover(item: self.$shop) { car in
            ShopFullScreen(car: car, prefs: self.model.settings)
        }
        .onChange(of: self.shop?.id) { _, id in
            if id == nil, let request = self.model.notificationRecord {
                self.model.notificationRecord = nil
                self.modal = .log(request)
            }
        }
        .onChange(of: self.modal?.id) { _, id in
            if id == nil, let request = self.model.notificationRecord {
                self.model.notificationRecord = nil
                self.modal = .log(request)
            }
        }
        .onChange(of: self.model.cars.map(\.id)) { _, ids in
            if let page = self.page {
                switch page {
                case .vehicle(let id), .report(let id), .stats(let id, _), .history(let id):
                    if !ids.contains(id) { self.page = nil; self.pdf = nil }
                }
            }
        }
        .onOpenURL { self.openFile($0) }
        .onChange(of: self.model.notificationRecord) { _, request in
            if let request, self.modal == nil, self.shop == nil {
                self.modal = .log(request)
                self.model.notificationRecord = nil
            }
        }
        .task { await self.model.beginPurchases() }
        .task(id: self.phase) {
            guard self.phase == .active else { return }
            if !self.model.available { self.model.load() }
            if !Launch.testing {
                self.model.now = .now
                self.model.change { $0.access.registerDay(self.model.now) }
            }
            await self.model.refreshNotificationStatus()
            self.firstLaunch()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                if !Launch.testing {
                    self.model.now = .now
                    self.model.change { $0.access.registerDay(self.model.now) }
                    await self.model.refreshNotificationStatus()
                }
            }
        }
        .task(id: self.reviewReady) {
            guard self.reviewReady else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            if self.reviewReady, self.model.change({ $0.access.reviewVersion = Launch.version }) { self.requestReview() }
        }
    }

    @ViewBuilder private var content: some View {
        switch self.page {
        case .vehicle(let id):
            if let car = self.model.car(id) {
                VehicleView(car: car, open: { self.open($0) }, serviceCard: { self.shop = car }, history: { self.page = .history(id) }, back: { self.page = nil },
                            report: { self.openReport(id) }, stats: { self.openStats(id, fuel: $0) })
            }
        case .report(let id):
            if self.model.car(id) != nil, let pdf = self.pdf {
                ReportView(packet: pdf, back: { self.page = .vehicle(id); self.pdf = nil },
                           cover: { self.modal = .share(id, .report) }, showCode: { self.modal = .code(.create(id)) })
            }
        case .history(let id):
            if let car = self.model.car(id) {
                VStack(spacing: 0) {
                    PageTitle(title: car.displayName, symbol: "chevron.left", actionLabel: L.t("action.back"), actionID: "history-back") {
                        self.page = .vehicle(id)
                    }.padding(.horizontal, 18)
                    HistoryView(cars: [car], fuelOnly: false, showTitle: false, prefs: self.model.settings,
                                select: { self.modal = .detail($0, $1) }, add: { self.open(.log(LogRequest(car: $0))) })
                }
            }
        case .stats(let id, let fuel):
            if let car = self.model.car(id) {
                StatsView(car: car, prefs: self.model.settings, fuel: fuel, back: { self.page = .vehicle(id) })
            }
        case nil:
            switch self.tab {
            case .home:
                HomeView(open: { self.open($0) }, vehicle: { self.page = .vehicle($0) },
                         settings: { self.tab = .settings })
            case .records, .fuel:
                HistoryView(cars: self.model.cars, fuelOnly: self.tab == .fuel, showTitle: true,
                            prefs: self.model.settings, select: { self.modal = .detail($0, $1) },
                            add: { self.open(.log(LogRequest(car: $0, fuel: self.tab == .fuel))) }).id(self.tab)
            case .settings:
                SettingsView(open: { self.open($0) })
            }
        }
    }

    @ViewBuilder private func sheet(for modal: Modal) -> some View {
        switch modal {
        case .log(let request):
            if let car = self.model.car(request.car) {
                LogForm(car: car, request: request)
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(22)
            }
        case .car(let id):
            if let id, let car = self.model.car(id) { CarEditor(car: car, editing: true) }
            else if id == nil { CarEditor(car: Vehicle(name: "", region: .current), editing: false) }
        case .tasks(let id):
            NavigationStack {
                TaskList(carID: id).toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L.t("action.close")) { self.modal = nil }.accessibilityIdentifier("tasks-close")
                    }
                }
            }
        case .detail(let id, let record):
            if let car = self.model.car(id), let entry = car.records.first(where: { $0.id == record }) {
                DetailView(entry: entry, car: car, prefs: self.model.settings)
            }
        case .paywall: Paywall()
        case .code(let intent): CodeView(intent: intent)
        case .share(let id, let kind):
            if let car = self.model.car(id) { SharePreview(car: car, kind: kind, prefs: self.model.settings) }
        case .importBackup(let url): BackupImportView(url: url)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases, id: \.self) { item in
                Button {
                    self.page = nil
                    self.pdf = nil
                    self.tab = item
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: item.icon).font(.system(size: 15, weight: .semibold))
                        Text(item.label).font(.caption2.weight(self.tab == item ? .bold : .medium))
                    }
                    .foregroundStyle(self.tab == item ? Theme.accent : Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("tab-" + item.rawValue)
                .accessibilityAddTraits(self.tab == item ? .isSelected : [])
            }
        }.padding(.top, 6).background(Theme.card.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Divider() }
            .accessibilityElement(children: .contain).accessibilityIdentifier("tab-bar")
    }

    private var reviewReady: Bool {
        !Launch.testing && self.phase == .active && self.tab == .home && self.page == nil && self.modal == nil && self.shop == nil
            && self.model.available && self.model.message == nil && self.model.access.seenPaywall
            && self.model.access.queuedMilestones.isEmpty && self.model.access.shouldReview(version: Launch.version)
    }

    private func firstLaunch() {
        if Launch.testing, Launch.args.contains("-paywall"), !self.didForcePaywall {
            self.didForcePaywall = true
            self.modal = .paywall
            return
        }
        guard !Launch.testing, self.modal == nil, self.shop == nil, !self.model.access.unlocked, !self.model.access.seenPaywall else { return }
        if self.model.change({ $0.access.seenPaywall = true }) { self.modal = .paywall }
    }

    private func open(_ target: Modal) {
        if case .car(nil) = target, !self.model.access.canAdd(vehicleCount: self.model.cars.count) {
            self.modal = .paywall
        } else {
            self.modal = target
        }
    }

    private func openReport(_ id: UUID) {
        guard self.model.access.allows(.pdf) else { self.modal = .paywall; return }
        guard let car = self.model.car(id) else { return }
        do {
            let data = ReportFiles.pdf(car: car, prefs: self.model.settings, date: self.model.now)
            let url = try ReportFiles.temp(data, name: "CarLog-History.pdf")
            if self.model.change({ _ = $0.access.consume(.pdf) }) {
                self.pdf = ReportPacket(data: data, url: url)
                self.page = .report(id)
            }
        } catch { self.model.message = L.t("error.export") }
    }

    private func openStats(_ id: UUID, fuel: Bool) {
        if self.model.access.unlocked { self.page = .stats(id, fuel) }
        else { self.modal = .paywall }
    }

    private func openFile(_ url: URL) {
        guard url.isFileURL, url.pathExtension.lowercased() == "carlog" else { return }
        self.modal = .importBackup(url)
    }
}
