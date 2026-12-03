import Foundation

struct Odometer {
    let today: Double
    let perDay: Double

    init(_ vehicle: Vehicle, on date: Date) {
        let all = vehicle.records.map { Reading(date: $0.date, km: $0.km) } + vehicle.readings
        let cutoff = Civil.add(-90, to: date)
        let valid = all.enumerated().filter { Civil.days($0.element.date, date) >= 0 && $0.element.km.isFinite && $0.element.km >= 0 }
            .sorted { $0.element.date == $1.element.date ? $0.offset < $1.offset : $0.element.date < $1.element.date }
            .map(\.element)
        guard let latest = valid.last else {
            today = 0
            perDay = 0
            return
        }
        let usable: (Reading) -> Bool = { Civil.days($0.date, latest.date) > 0 && $0.km <= latest.km }
        let earlier = valid.first { $0.date >= cutoff && usable($0) } ?? valid.first(where: usable)
        let elapsed = earlier.map { Civil.days($0.date, latest.date) } ?? 0
        perDay = elapsed > 0 ? (latest.km - (earlier?.km ?? latest.km)) / Double(elapsed) : 0
        today = (latest.km + perDay * Double(max(0, Civil.days(latest.date, date)))).rounded(.down)
    }
}

struct DueItem: Identifiable {
    var id: UUID { task.id }
    let vehicle: Vehicle
    let task: ServiceTask
    let today: Date
    let km: Double
    let kmLeft: Double?
    let dateLeft: Int?
    let predictedDate: Date?
    let progress: Double

    var days: Int { predictedDate.map { Civil.days(today, $0) } ?? Int.max }

    init(vehicle: Vehicle, task: ServiceTask, on date: Date, odometer: Odometer) {
        self.vehicle = vehicle
        self.task = task
        today = date
        km = odometer.today
        let distance = task.upcomingKM.map { $0 - odometer.today }
        let targetDate = task.postponedKM == nil ? task.upcomingDate : nil
        kmLeft = distance
        dateLeft = targetDate.map { Civil.days(date, $0) }
        var dates = [Date]()
        if let targetDate { dates.append(Civil.start(targetDate)) }
        if let distance {
            if distance <= 0 {
                let days = distance < 0 ? -max(1, Int(min(36_500, abs(distance) / max(odometer.perDay, 1)))) : 0
                dates.append(Civil.add(days, to: date))
            } else if odometer.perDay > 0 {
                let days = (distance / odometer.perDay).rounded(.up)
                if days <= 36_500 { dates.append(Civil.add(Int(days), to: date)) }
            }
        }
        predictedDate = dates.min()
        var fractions = [Double]()
        if let distance, let period = task.periodKM, period > 0 { fractions.append(1 - distance / period) }
        if let targetDate {
            let anchor = task.scheduleDate ?? task.lastDate
            let span = Civil.days(anchor, targetDate)
            if span > 0 { fractions.append(Double(Civil.days(anchor, date)) / Double(span)) }
        }
        progress = max(0, min(1, fractions.max() ?? 0))
    }

    func summary(_ units: Distance) -> String {
        if days < 0 {
            var late = [String]()
            if let kmLeft, kmLeft < 0 { late.append(units.text(abs(kmLeft))) }
            if let dateLeft, dateLeft < 0 { late.append(L.f("due.days", String(abs(dateLeft)))) }
            return L.f("due.over", late.joined(separator: " / "))
        }
        if days == 0 { return L.t("due.today") }
        switch (kmLeft, dateLeft) {
        case let (distance?, time?): return L.f("due.both", units.text(max(0, distance)), L.f("due.days", String(time)))
        case let (distance?, nil): return L.f("due.left", units.text(max(0, distance)))
        case let (nil, time?): return L.f("due.left", L.f("due.days", String(time)))
        case (nil, nil): return L.t("due.none")
        }
    }
}

enum HeroState: String { case normal, today, overdue, clear, garage, manual, multi }

enum DueEngine {
    static func items(_ vehicles: [Vehicle], on date: Date) -> [DueItem] {
        vehicles.flatMap { vehicle in
            let odometer = Odometer(vehicle, on: date)
            return vehicle.tasks.filter { $0.upcomingDate != nil || $0.upcomingKM != nil }.map {
                DueItem(vehicle: vehicle, task: $0, on: date, odometer: odometer)
            }
        }.sorted {
            if $0.predictedDate != $1.predictedDate {
                return ($0.predictedDate ?? .distantFuture) < ($1.predictedDate ?? .distantFuture)
            }
            if $0.days < 0 && $0.kmLeft != $1.kmLeft { return ($0.kmLeft ?? 0) < ($1.kmLeft ?? 0) }
            if $0.predictedDate == nil && $0.kmLeft != $1.kmLeft { return ($0.kmLeft ?? .infinity) < ($1.kmLeft ?? .infinity) }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    static func state(_ vehicles: [Vehicle], item: DueItem?) -> HeroState {
        guard !vehicles.isEmpty else { return .garage }
        guard let item else { return .manual }
        if item.days < 0 { return .overdue }
        if item.days == 0 { return .today }
        if item.days > 90, item.predictedDate != nil,
           !items(vehicles, on: item.today).contains(where: { $0.predictedDate == nil }) { return .clear }
        return vehicles.count > 1 ? .multi : .normal
    }
}
