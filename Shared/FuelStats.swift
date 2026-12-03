import Foundation

struct FuelStats {
    static func rates(_ car: Vehicle, economy: Economy) -> [UUID: Double] {
        let entries = car.records.filter(\.isFuel).sorted { $0.date < $1.date }
        var previous: Double?
        var used: Double = 0
        var result = [UUID: Double]()
        for item in entries {
            used += item.liters ?? 0
            if item.fullTank ?? true {
                if let previous, let estimate = economy.value(km: item.km - previous, liters: used) {
                    result[item.id] = estimate
                }
                previous = item.km
                used = 0
            }
        }
        return result
    }

    static func text(_ entry: LogEntry, in car: Vehicle, prefs: Preferences) -> String? {
        guard entry.isFuel, let value = Self.rates(car, economy: prefs.economy)[entry.id] else { return nil }
        return Units.number(value) + " " + prefs.economy.label
    }
}

struct Spending {
    let entries: [LogEntry]
    var maintenance: Double { entries.filter { !$0.isFuel }.reduce(0) { $0 + ($1.amount ?? 0) } }
    var fuel: Double { entries.filter(\.isFuel).reduce(0) { $0 + ($1.amount ?? 0) } }
    var perKM: Double? {
        let ordered = entries.sorted { $0.date < $1.date }
        guard let first = ordered.first, let last = ordered.last, last.km > first.km else { return nil }
        return (maintenance + fuel) / (last.km - first.km)
    }

    static func thisYear(_ car: Vehicle, now: Date = .now) -> Self {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: now)
        return Self(entries: car.records.filter { calendar.component(.year, from: $0.date) == year })
    }
}
