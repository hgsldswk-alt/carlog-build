import Foundation

struct Vehicle: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var region: Region
    var make = ""
    var model = ""
    var year = ""
    var plate = ""
    var vin = ""
    var oil = ""
    var capacity = ""
    var filter = ""
    var tires = ""
    var pressure = ""
    var insurance: Date?
    var photo: Data?
    var illustration = "car1"
    var readings: [Reading] = []
    var tasks: [ServiceTask] = []
    var records: [LogEntry] = []

    var displayName: String {
        name.isEmpty ? [make, model].filter { !$0.isEmpty }.joined(separator: " ") : name
    }
    var timeline: [LogEntry] { records.sorted { $0.date > $1.date } }
}

struct Reading: Codable, Equatable {
    var date: Date
    var km: Double
}

struct ServiceTask: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var preset: String?
    var art: String?
    var periodKM: Double?
    var months: Int?
    var lastDate: Date
    var lastKM: Double
    var scheduleDate: Date?
    var scheduleKM: Double?
    var fixedDate: Date?
    var notifyAfter: Date?
    var postponedKM: Double?
    var reminderRevision: UUID?

    var reminderKey: String { (reminderRevision ?? id).uuidString }

    var label: String { preset.map { L.t("preset." + $0) } ?? title }
    var image: Artwork { Artwork.resolve(title: label, preset: preset, manual: art) }
    var upcomingDate: Date? {
        if let fixedDate { return fixedDate }
        guard let months else { return nil }
        return Calendar.current.date(byAdding: .month, value: months, to: scheduleDate ?? lastDate)
    }
    var upcomingKM: Double? {
        postponedKM ?? periodKM.map { (scheduleKM ?? lastKM) + $0 }
    }

    mutating func complete(on date: Date, at km: Double) {
        reminderRevision = UUID()
        scheduleDate = nil
        scheduleKM = nil
        notifyAfter = nil
        postponedKM = nil
        if fixedDate != nil {
            fixedDate = months.flatMap { Calendar.current.date(byAdding: .month, value: $0, to: date) }
        }
        lastDate = date
        lastKM = km
    }

    mutating func skip(on date: Date, at km: Double) {
        reminderRevision = UUID()
        if let due = upcomingDate, let months {
            let anchor = max(Civil.start(date), Civil.start(due))
            if fixedDate != nil {
                fixedDate = Calendar.current.date(byAdding: .month, value: months, to: anchor)
            } else {
                scheduleDate = anchor
            }
        } else if fixedDate != nil {
            fixedDate = nil
        }
        if periodKM != nil { scheduleKM = max(km, upcomingKM ?? km) }
        postponedKM = nil
        notifyAfter = nil
    }

    mutating func postpone(by km: Double, current: Double) {
        reminderRevision = UUID()
        postponedKM = max(current, upcomingKM ?? current) + km
        notifyAfter = nil
    }
}

struct LogEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var date: Date
    var km: Double
    var items: [ServiceEvent] = []
    var liters: Double?
    var fullTank: Bool? = nil
    var amount: Double?
    var note = ""
    var receiptLocation = ""
    var photos: [Data] = []
    var onTime: Bool? = nil

    var isFuel: Bool { liters != nil }
    func title(_ volume: Volume) -> String {
        if let liters { return L.f("record.fuelAmount", volume.text(liters)) }
        return items.map(\.label).joined(separator: " + ")
    }
    var image: String { isFuel ? "fuel" : items.first?.art ?? "tools" }
}

struct ServiceEvent: Codable, Equatable {
    var taskID: UUID
    var title: String
    var preset: String?
    var art: String
    var label: String { preset.map { L.t("preset." + $0) } ?? title }

    init(_ task: ServiceTask) {
        taskID = task.id
        title = task.title
        preset = task.preset
        art = task.image.rawValue
    }
}

enum Region: String, Codable, CaseIterable, Identifiable {
    case general, japan, us, uk
    var id: Self { self }
    var label: String { L.t("region." + rawValue) }
    static var current: Region {
        switch Locale.current.region?.identifier {
        case "JP": return .japan
        case "US": return .us
        case "GB": return .uk
        default: return .general
        }
    }
}

struct Garage: Codable, Equatable {
    var vehicles: [Vehicle] = []
    var settings = Preferences()

    mutating func applyPresets(car id: UUID, on date: Date) {
        guard let index = vehicles.firstIndex(where: { $0.id == id }) else { return }
        let vehicle = vehicles[index]
        let km = Odometer(vehicle, on: date).today
        let existing = Set(vehicle.tasks.compactMap(\.preset))
        vehicles[index].tasks += Preset.available(for: vehicle.region)
            .filter { $0.common && !existing.contains($0.id) }.map { $0.task(on: date, km: km) }
    }
}

enum Sample: String, Codable, CaseIterable { case pdf, csv, scan }

enum Milestone: String, Codable, CaseIterable, Identifiable {
    case sixMonths, twenty
    var id: Self { self }
}

struct Access: Codable, Equatable {
    var pro = false
    var seenPaywall = false
    var samples: Set<Sample> = []
    var reviewVersion: String?
    var reviewDays: [Date] = []
    var coreRecords = 0
    var milestones: Set<Milestone> = []
    var queuedMilestones: [Milestone] = []

    var unlocked: Bool { pro || Launch.freePeriod }
    func canAdd(vehicleCount: Int) -> Bool { unlocked || vehicleCount == 0 }
    func allows(_ feature: Sample) -> Bool { unlocked || !samples.contains(feature) }

    @discardableResult
    mutating func consume(_ feature: Sample) -> Bool {
        guard allows(feature) else { return false }
        if !unlocked { samples.insert(feature) }
        return true
    }

    mutating func registerDay(_ date: Date) {
        let day = Civil.start(date)
        if reviewDays.count < 3, !reviewDays.contains(where: { Civil.days($0, day) == 0 }) { reviewDays.append(day) }
    }

    func shouldReview(version: String) -> Bool {
        coreRecords >= 3 && reviewDays.count >= 3 && reviewVersion != version
    }

    mutating func updateMilestones(vehicles: [Vehicle], today: Date) {
        let services = vehicles.flatMap(\.records).filter { !$0.isFuel }
        let recent = Calendar.current.date(byAdding: .month, value: -6, to: Civil.start(today)) ?? today
        let sixMonths = vehicles.contains { vehicle in
            let entries = vehicle.records.filter { !$0.isFuel && ($0.onTime != nil) }
            let window = entries.filter { Civil.start($0.date) >= recent }
            return entries.contains { Civil.start($0.date) <= recent && $0.onTime == true }
                && !window.isEmpty && window.allSatisfy { $0.onTime == true }
                && !DueEngine.items([vehicle], on: today).contains { $0.days < 0 }
        }
        for (milestone, achieved) in [(Milestone.sixMonths, sixMonths), (.twenty, services.count >= 20)] {
            if achieved && milestones.insert(milestone).inserted { queuedMilestones.append(milestone) }
        }
    }
}

struct AppState: Codable, Equatable {
    var garage = Garage()
    var access = Access()
}

enum Launch {
    static let freePeriod = false
    static let args = ProcessInfo.processInfo.arguments
    static let testing = args.contains("-ui-testing") || args.contains("-seed")
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
    static var storeURL: URL? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "APP_STORE_ID") as? String,
              !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return URL(string: "https://apps.apple.com/app/id" + id)
    }
}

enum L {
    static func t(_ key: String) -> String { NSLocalizedString(key, comment: "") }
    static func f(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: t(key), locale: Locale.current, arguments: arguments)
    }
}

enum Civil {
    static func start(_ date: Date) -> Date { Calendar.current.startOfDay(for: date) }
    static func days(_ from: Date, _ to: Date) -> Int {
        Calendar.current.dateComponents([.day], from: start(from), to: start(to)).day ?? 0
    }
    static func add(_ days: Int, to date: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: start(date)) ?? date
    }
    static func text(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
}
