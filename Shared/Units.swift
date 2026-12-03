import Foundation

enum Distance: String, Codable, CaseIterable, Identifiable {
    case km, mi
    var id: Self { self }
    var scale: Double { self == .km ? 1 : 1.609344 }
    func asKM(_ value: Double) -> Double { value * scale }
    func fromKM(_ value: Double) -> Double { value / scale }
    func text(_ km: Double) -> String {
        fromKM(km).formatted(.number.precision(.fractionLength(0))) + " " + rawValue
    }
}

enum Volume: String, Codable, CaseIterable, Identifiable {
    case liter, us, imperial
    var id: Self { self }
    var liters: Double {
        switch self {
        case .liter: return 1
        case .us: return 3.785411784
        case .imperial: return 4.54609
        }
    }
    var label: String { L.t("volume." + rawValue) }
    func text(_ value: Double) -> String { Units.number(value / liters) + " " + label }
}

enum Economy: String, Codable, CaseIterable, Identifiable {
    case kmL, liters100, mpgUS, mpgCA, mpgUK, mpgImperial, gal100US, gal100Imperial, kmGalUS, kmGalImperial, miL
    var id: Self { self }
    var label: String { L.t("economy." + rawValue) }

    func value(km: Double, liters: Double) -> Double? {
        guard km > 0, liters > 0 else { return nil }
        let rate = km / liters
        let miles = Distance.mi.fromKM(km)
        switch self {
        case .kmL: return rate
        case .liters100: return 100 / rate
        case .mpgUS: return miles * Volume.us.liters / liters
        case .mpgCA, .mpgUK, .mpgImperial: return miles * Volume.imperial.liters / liters
        case .gal100US: return 100 * liters / Volume.us.liters / miles
        case .gal100Imperial: return 100 * liters / Volume.imperial.liters / miles
        case .kmGalUS: return rate * Volume.us.liters
        case .kmGalImperial: return rate * Volume.imperial.liters
        case .miL: return miles / liters
        }
    }
}

struct Preferences: Codable, Equatable {
    var distance: Distance
    var volume: Volume
    var economy: Economy
    var currency: String
    var reminders = true

    init(region: Region = .current) {
        distance = region == .us || region == .uk ? .mi : .km
        switch region {
        case .japan:
            volume = .liter
            economy = .kmL
            currency = "JPY"
        case .us:
            volume = .us
            economy = .mpgUS
            currency = "USD"
        case .uk:
            volume = .liter
            economy = .mpgUK
            currency = "GBP"
        case .general:
            volume = .liter
            economy = .liters100
            currency = Locale.current.currency?.identifier ?? "USD"
        }
    }

    func money(_ amount: Double) -> String { amount.formatted(.currency(code: currency)) }
}

enum Units {
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
    static func input(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }
    static func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let style = FloatingPointFormatStyle<Double>.number.locale(.current)
        let value = (try? style.parseStrategy.parse(trimmed)) ?? Double(trimmed)
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }
}
