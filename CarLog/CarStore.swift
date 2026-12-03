import Foundation
import StoreKit
import SwiftUI
import WidgetKit

@MainActor
final class CarStore: ObservableObject {
    @Published private(set) var state = AppState()
    @Published private(set) var available = true
    @Published var message: String?
    @Published var now = Launch.testing ? Seed.anchor : Date.now
    @Published var denied = false
    @Published var notificationRecord: LogRequest?
    @Published private(set) var storeProduct: Product?
    @Published private(set) var buying = false

    private let store = LocalStore()
    private let notifications = ServiceNotifications()
    private var listener: Task<Void, Never>?
    private var revision = 0
    static let productID = "com.hgsldswk.carlog.pro"

    init() {
        if Launch.testing { self.state = Seed.state(now: self.now) }
        else { self.load() }
        self.notifications.handle = { [weak self] response in
            await self?.handle(response)
        }
        if !Launch.testing { self.notifications.install() }
    }

    deinit { listener?.cancel() }

    var cars: [Vehicle] { state.garage.vehicles }
    var settings: Preferences { state.garage.settings }
    var access: Access { state.access }
    var due: [DueItem] { DueEngine.items(cars, on: now) }

    func load() {
        do {
            self.state = try self.store.load()
            self.available = true
        } catch {
            self.available = false
            self.message = L.t("error.load")
        }
    }

    @discardableResult
    func change(_ mutate: (inout AppState) -> Void) -> Bool {
        guard self.available else { return false }
        let previous = self.state
        var copy = previous
        mutate(&copy)
        guard copy != self.state else { return true }
        do {
            if !Launch.testing { try self.store.save(copy) }
            self.state = copy
            if !Launch.testing, (copy.garage != previous.garage || copy.access.unlocked != previous.access.unlocked) {
                WidgetCenter.shared.reloadTimelines(ofKind: LocalStore.widget)
                self.notifications.schedule(copy.garage, now: self.now)
            }
            return true
        } catch {
            self.message = L.t("error.save")
            return false
        }
    }

    func car(_ id: UUID) -> Vehicle? { self.cars.first { $0.id == id } }

    @discardableResult
    func updateCar(_ car: Vehicle, initialKM: Double? = nil, templates: Bool = false) -> Bool {
        let existing = self.car(car.id) != nil
        guard existing || self.access.canAdd(vehicleCount: self.cars.count) else { return false }
        return self.change {
            var car = car
            if let current = $0.garage.vehicles.first(where: { $0.id == car.id }) {
                car.records = current.records
                car.tasks = current.tasks
                car.readings = current.readings
                car.illustration = current.illustration
            } else if !$0.garage.vehicles.isEmpty { car.illustration = "car2" }
            if let initialKM { car.readings.append(Reading(date: self.now, km: initialKM)) }
            if let insurance = car.insurance {
                if let index = car.tasks.firstIndex(where: { $0.preset == "insurance" }) {
                    if car.tasks[index].fixedDate != insurance {
                        car.tasks[index].reminderRevision = UUID()
                        car.tasks[index].fixedDate = insurance
                        car.tasks[index].notifyAfter = nil
                        car.tasks[index].postponedKM = nil
                    }
                } else if let preset = Preset.all.first(where: { $0.id == "insurance" }) {
                    var task = preset.task(on: self.now, km: initialKM ?? Odometer(car, on: self.now).today)
                    task.fixedDate = insurance
                    car.tasks.append(task)
                }
            } else if let index = car.tasks.firstIndex(where: { $0.preset == "insurance" }), car.tasks[index].fixedDate != nil {
                car.tasks[index].reminderRevision = UUID()
                car.tasks[index].fixedDate = nil
                car.tasks[index].notifyAfter = nil
            }
            if let index = $0.garage.vehicles.firstIndex(where: { $0.id == car.id }) {
                let gainedJapanesePresets = car.region == .japan && $0.garage.vehicles[index].region != .japan
                $0.garage.vehicles[index] = car
                if gainedJapanesePresets { $0.garage.applyPresets(car: car.id, on: self.now) }
            } else {
                if $0.garage.vehicles.isEmpty {
                    let enabled = $0.garage.settings.reminders
                    $0.garage.settings = Preferences(region: car.region)
                    $0.garage.settings.reminders = enabled
                }
                $0.garage.vehicles.append(car)
                if templates { $0.garage.applyPresets(car: car.id, on: self.now) }
            }
        }
    }

    func deleteCar(_ carID: UUID) {
        self.change { $0.garage.vehicles.removeAll { $0.id == carID } }
    }

    func applyPresets(car: UUID) {
        self.change { $0.garage.applyPresets(car: car, on: self.now) }
        self.requestNotifications()
    }

    @discardableResult
    func log(_ entry: LogEntry, for id: UUID) -> Bool {
        guard let index = self.cars.firstIndex(where: { $0.id == id }) else { return false }
        let result = self.change { state in
            var car = state.garage.vehicles[index]
            var entry = entry
            if !entry.isFuel {
                let matches = Set(entry.items.map(\.taskID))
                let states = car.tasks.filter { matches.contains($0.id) }
                entry.onTime = states.isEmpty ? nil : states.allSatisfy { task in
                    let mileage = task.upcomingKM.map { entry.km <= $0 } ?? true
                    let date = task.postponedKM == nil ? task.upcomingDate.map { Civil.days(entry.date, $0) >= 0 } ?? true : true
                    return mileage && date
                }
                let known = Set(car.tasks.compactMap(\.preset))
                for event in entry.items {
                    if let presetID = event.preset, !known.contains(presetID),
                       let preset = Preset.all.first(where: { $0.id == presetID }) {
                        var next = preset.task(on: entry.date, km: entry.km)
                        next.id = event.taskID
                        car.tasks.append(next)
                    }
                }
                for i in car.tasks.indices where matches.contains(car.tasks[i].id) && Civil.days(car.tasks[i].lastDate, entry.date) >= 0 {
                    car.tasks[i].complete(on: entry.date, at: entry.km)
                    if car.tasks[i].preset == "insurance" { car.insurance = car.tasks[i].fixedDate }
                }
            }
            car.records.append(entry)
            state.garage.vehicles[index] = car
            state.access.coreRecords += 1
            state.access.registerDay(self.now)
            state.access.updateMilestones(vehicles: state.garage.vehicles, today: self.now)
        }
        if result { self.requestNotifications() }
        return result
    }

    func quickComplete(_ item: DueItem) {
        let entry = LogEntry(date: self.now, km: item.km, items: [ServiceEvent(item.task)])
        self.log(entry, for: item.vehicle.id)
    }

    func act(_ action: String, on item: DueItem) {
        self.change { state in
            guard let c = state.garage.vehicles.firstIndex(where: { $0.id == item.vehicle.id }),
                  let t = state.garage.vehicles[c].tasks.firstIndex(where: { $0.id == item.id }) else { return }
            var task = state.garage.vehicles[c].tasks[t]
            switch action {
            case ServiceNotifications.skip: task.skip(on: self.now, at: item.km)
            case ServiceNotifications.postpone: task.postpone(by: 500, current: item.km)
            case ServiceNotifications.tomorrow:
                task.reminderRevision = UUID()
                task.notifyAfter = Civil.add(1, to: self.now)
            default: return
            }
            state.garage.vehicles[c].tasks[t] = task
            if task.preset == "insurance" { state.garage.vehicles[c].insurance = task.fixedDate }
        }
    }

    func requestNotifications() {
        guard !Launch.testing, self.settings.reminders else { return }
        Task { [weak self] in
            guard let self else { return }
            await self.notifications.request()
            await self.refreshNotificationStatus()
        }
    }

    func refreshNotificationStatus() async {
        if Launch.testing {
            self.denied = Launch.args.contains("-denied")
            return
        }
        self.denied = await self.notifications.denied()
        self.notifications.schedule(self.state.garage, now: self.now)
    }

    private func handle(_ response: ReminderResponse) {
        self.now = .now
        if !self.available { self.load() }
        guard let item = self.due.first(where: { $0.id == response.task }),
              item.task.reminderKey == response.revision else { return }
        switch response.action {
        case ServiceNotifications.complete:
            self.quickComplete(item)
        case ServiceNotifications.skip, ServiceNotifications.postpone:
            self.act(response.action, on: item)
        default:
            self.notificationRecord = LogRequest(car: item.vehicle.id, preselect: item.id)
        }
    }

    func beginPurchases() async {
        guard !Launch.testing, !Launch.freePeriod, self.listener == nil else { return }
        self.listener = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard !Task.isCancelled else { return }
                if case .verified(let transaction) = result { await self?.apply(transaction) }
            }
        }
        await self.refreshPurchase()
    }

    private func refreshPurchase() async {
        self.revision += 1
        let stamp = self.revision
        var active = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.productID,
               transaction.productType == .nonConsumable, transaction.revocationDate == nil { active = true }
        }
        if stamp == self.revision { self.change { $0.access.pro = active } }
    }

    func loadProduct() async {
        guard !Launch.testing, self.storeProduct == nil, !self.buying else { return }
        self.storeProduct = try? await Product.products(for: [Self.productID]).first { $0.type == .nonConsumable }
    }

    func buy() async {
        guard !self.buying else { return }
        await self.loadProduct()
        guard let product = self.storeProduct, !self.buying else {
            if self.storeProduct == nil { self.message = L.t("purchase.unavailable") }
            return
        }
        self.buying = true
        defer { self.buying = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)): await self.apply(transaction)
            case .success(.unverified): self.message = L.t("purchase.failed")
            case .pending: self.message = L.t("purchase.pending")
            case .userCancelled: break
            @unknown default: self.message = L.t("purchase.failed")
            }
        } catch { self.message = L.t("purchase.failed") }
    }

    func restore() async {
        guard !self.buying, !Launch.testing else { return }
        self.buying = true
        defer { self.buying = false }
        do {
            try await AppStore.sync()
            await self.refreshPurchase()
            self.message = L.t(self.access.unlocked ? "purchase.restored" : "purchase.none")
        } catch { self.message = L.t("purchase.failed") }
    }

    private func apply(_ transaction: StoreKit.Transaction) async {
        guard transaction.productID == Self.productID, transaction.productType == .nonConsumable else { return }
        self.revision += 1
        if self.change({ $0.access.pro = transaction.revocationDate == nil }) { await transaction.finish() }
    }
}

struct LogRequest: Identifiable, Equatable {
    var id = UUID()
    let car: UUID
    var fuel = false
    var preselect: UUID?
}
