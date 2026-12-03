import Foundation

enum Seed {
    static let outback = UUID(uuidString: "1A000000-0000-0000-0000-000000000001")!
    static let crv = UUID(uuidString: "1A000000-0000-0000-0000-000000000002")!

    static var anchor: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12)) ?? .now }

    static func state(now: Date) -> AppState {
        var state = AppState()
        state.access.pro = Launch.args.contains("-pro")
        state.access.seenPaywall = true
        state.garage.settings = Preferences(region: .japan)
        let past = Civil.add(-30, to: now)
        let early = Civil.add(-50, to: now)
        var a = Vehicle(id: Self.outback, name: L.t("seed.outback"), region: .japan, make: "Subaru", model: "Outback",
                        year: "2019", plate: "品川 300 あ 12-34", vin: "JF2BT000000004471", oil: "0W-20",
                        capacity: "4.8 L", filter: "15208-AA170", tires: "225/60R18", pressure: "240 / 230 kPa")
        var b = Vehicle(id: Self.crv, name: L.t("seed.crv"), region: .japan, make: "Honda", model: "CR-V",
                        year: "2018", oil: "0W-20", illustration: "car2")
        a.readings = [Reading(date: Civil.add(-10, to: now), km: 41_700), Reading(date: now, km: 42_200)]
        b.readings = [Reading(date: Civil.add(-5, to: now), km: 89_000), Reading(date: now, km: 89_200)]
        var oil = Self.task("oil", date: past, km: 38_020)
        oil.fixedDate = Civil.add(23, to: now)
        var rotation = Self.task("rotate", date: early, km: 38_400)
        rotation.fixedDate = Civil.add(46, to: now)
        var inspection = Self.task("shaken", date: Civil.add(-330, to: now), km: 34_000)
        inspection.fixedDate = Civil.add(134, to: now)
        var brakes = Self.task("brakePads", date: early, km: 48_900)
        brakes.fixedDate = Civil.add(150, to: now)
        a.tasks = [oil, rotation, inspection]
        b.tasks = [brakes]
        let filter = Self.task("oilFilter", date: past, km: 38_020)
        a.records = [
            LogEntry(date: past, km: 40_600, items: [ServiceEvent(oil), ServiceEvent(filter)], amount: 4_620,
                     receiptLocation: L.t("seed.glovebox")),
            LogEntry(date: early, km: 38_400, items: [ServiceEvent(rotation)], amount: 1_650),
            LogEntry(date: Civil.add(-90, to: now), km: 36_100, items: [ServiceEvent(inspection)], amount: 98_000),
            LogEntry(date: Civil.add(-32, to: now), km: 40_500, liters: 35.2, fullTank: true, amount: 5_920),
            LogEntry(date: Civil.add(-22, to: now), km: 41_150, liters: 38.2, fullTank: true, amount: 6_240)
        ]
        if Launch.args.contains("-state-garage") { state.garage.vehicles = []; return state }
        if Launch.args.contains("-state-manual") { a.tasks = []; state.garage.vehicles = [a]; return state }
        if Launch.args.contains("-state-today") {
            rotation.fixedDate = now
            a.tasks = [rotation]
        } else if Launch.args.contains("-state-overdue") {
            brakes.lastKM = 1_900
            brakes.fixedDate = Civil.add(-5, to: now)
            a.tasks = [brakes]
        } else if Launch.args.contains("-state-clear") {
            a.tasks = [inspection]
        } else if Launch.args.contains("-state-store") {
            b.tasks = [Self.task("shaken", date: now, km: 89_200)]
            state.garage.vehicles = [a, b]
            return state
        } else if Launch.args.contains("-state-multi") {
            var soon = inspection
            soon.id = UUID()
            soon.fixedDate = Civil.add(12, to: now)
            b.tasks = [soon]
            state.garage.vehicles = [a, b]
            return state
        }
        if Launch.args.contains("-state-normal") || Launch.args.contains(where: { $0.hasPrefix("-state-") }) {
            state.garage.vehicles = [a]
        } else {
            state.garage.vehicles = [a, b]
        }
        return state
    }

    private static func task(_ id: String, date: Date, km: Double) -> ServiceTask {
        Preset.all.first { $0.id == id }!.task(on: date, km: km)
    }
}
