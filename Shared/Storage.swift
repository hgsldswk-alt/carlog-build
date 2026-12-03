import Foundation

struct LocalStore {
    static let group = "group.com.hgsldswk.carlog"
    static let widget = "NextService"

    let directory: URL?
    init(directory: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: LocalStore.group)) {
        self.directory = directory
    }
    private var file: URL {
        get throws {
            guard let directory else { throw StoreIssue.container }
            return directory.appendingPathComponent("carlog.json")
        }
    }
    func load() throws -> AppState {
        let source = try file
        do { return try JSONDecoder().decode(AppState.self, from: Data(contentsOf: source)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return AppState() }
    }
    func save(_ state: AppState) throws {
        let target = try file
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: target, options: [.atomic, .completeFileProtection])
    }
}

enum StoreIssue: Error { case container, invalid, tooLong, locked }

struct Backup: Codable {
    let version: Int
    let garage: Garage

    init(_ garage: Garage) { version = 1; self.garage = garage }

    static func read(_ bytes: Data) throws -> Garage {
        let backup = try JSONDecoder().decode(Backup.self, from: bytes)
        guard backup.version == 1,
              Set(backup.garage.vehicles.map(\.id)).count == backup.garage.vehicles.count,
              backup.garage.settings.currency.utf8.count == 3,
              backup.garage.settings.currency.utf8.allSatisfy({ (65...90).contains($0) }),
              backup.garage.vehicles.allSatisfy(Self.valid) else { throw StoreIssue.invalid }
        return backup.garage
    }

    private static func valid(_ car: Vehicle) -> Bool {
        let allPresets = Set(Preset.all.map(\.id))
        return !car.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && Set(car.tasks.map(\.id)).count == car.tasks.count
            && Set(car.records.map(\.id)).count == car.records.count
            && car.readings.allSatisfy { validMileage($0.km) && validDate($0.date) }
            && car.tasks.allSatisfy {
                validMileage($0.lastKM) && validDate($0.lastDate)
                    && ($0.preset.map(allPresets.contains) ?? !$0.title.trimmingCharacters(in: .whitespaces).isEmpty)
                    && ($0.months.map { (1...1200).contains($0) } ?? true)
                    && ($0.periodKM.map { validMileage($0) && $0 > 0 } ?? true)
                    && ([$0.scheduleKM, $0.postponedKM].compactMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 100_000_000_000 })
                    && ([$0.scheduleDate, $0.fixedDate, $0.notifyAfter].compactMap { $0 }.allSatisfy(validDate))
            }
            && car.records.allSatisfy {
                validMileage($0.km) && validDate($0.date)
                    && ($0.liters.map { $0.isFinite && $0 > 0 && $0 <= 100_000 } ?? !$0.items.isEmpty)
                    && ($0.amount.map { $0.isFinite && $0 >= 0 && $0 <= 1_000_000_000 } ?? true)
                    && $0.items.allSatisfy { $0.preset.map(allPresets.contains) ?? true }
            }
    }
    static func validMileage(_ value: Double) -> Bool { value.isFinite && (0...10_000_000).contains(value) }
    static func validDate(_ date: Date) -> Bool { abs(date.timeIntervalSince1970) < 10_000_000_000 }
}

struct VehicleCode {
    static let prefix = "CAR1:"
    static let maxLength = 200
    let model: String
    let tasks: [ServiceTask]

    var suggestedRegion: Region {
        tasks.contains { $0.preset == "shaken" || $0.preset == "japan12" } ? .japan : .current
    }

    static func clean(_ raw: String) -> String {
        let safe = raw.unicodeScalars.filter {
            CharacterSet.letters.contains($0) || CharacterSet.nonBaseCharacters.contains($0)
                || CharacterSet.decimalDigits.contains($0) || " ._()-/+".unicodeScalars.contains($0)
        }
        return String(String.UnicodeScalarView(safe)).trimmingCharacters(in: .whitespaces)
    }

    func encode() throws -> String {
        guard Self.clean(model) == model, (1...64).contains(model.utf8.count), tasks.count <= 32 else { throw StoreIssue.invalid }
        var bytes = [UInt8(model.utf8.count)] + Array(model.utf8)
        bytes.append(UInt8(tasks.count))
        for task in tasks {
            if let id = task.preset, let index = Preset.all.firstIndex(where: { $0.id == id }) {
                let template = Preset.all[index]
                if template.km == task.periodKM && template.months == task.months {
                    bytes.append(UInt8(index + 1))
                    continue
                }
                bytes.append(UInt8(index + 1) | 0x80)
            } else {
                guard task.preset == nil, Self.clean(task.title) == task.title,
                      (1...64).contains(task.title.utf8.count) else { throw StoreIssue.invalid }
                bytes += [0, UInt8(task.title.utf8.count)] + Array(task.title.utf8)
            }
            let km = task.periodKM ?? 0
            let months = task.months ?? 0
            guard Backup.validMileage(km), (0...1200).contains(months), km > 0 || months > 0,
                  km == 0 || km * 1_000_000 >= 1 else { throw StoreIssue.invalid }
            Self.append(UInt64((km * 1_000_000).rounded()), to: &bytes)
            Self.append(UInt64(months), to: &bytes)
        }
        let code = Self.prefix + Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        guard code.count <= Self.maxLength else { throw StoreIssue.tooLong }
        return code
    }

    static func decode(_ raw: String, on date: Date) throws -> VehicleCode {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.hasPrefix(prefix), code.count <= maxLength else { throw StoreIssue.invalid }
        let payload = String(code.dropFirst(prefix.count))
        guard !payload.isEmpty, payload.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }) else { throw StoreIssue.invalid }
        let b64 = payload.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard let data = Data(base64Encoded: b64.padding(toLength: (b64.count + 3) / 4 * 4, withPad: "=", startingAt: 0))
        else { throw StoreIssue.invalid }
        var reader = Reader(bytes: Array(data))
        let model = try reader.label()
        let count = Int(try reader.byte())
        guard count <= 32 else { throw StoreIssue.invalid }
        var tasks = [ServiceTask]()
        var seen = Set<String>()
        for _ in 0..<count {
            let tag = try reader.byte()
            let index = Int(tag & 0x7f) - 1
            var task: ServiceTask
            if tag == 0 {
                task = try ServiceTask(title: reader.label(), lastDate: date, lastKM: 0)
            } else {
                guard Preset.all.indices.contains(index) else { throw StoreIssue.invalid }
                let preset = Preset.all[index]
                guard seen.insert(preset.id).inserted else { throw StoreIssue.invalid }
                task = preset.task(on: date, km: 0)
            }
            if tag == 0 || tag & 0x80 != 0 {
                let km = Double(try reader.integer()) / 1_000_000
                let months = Int(try reader.integer())
                guard Backup.validMileage(km), (0...1200).contains(months), km > 0 || months > 0 else { throw StoreIssue.invalid }
                task.periodKM = km > 0 ? km : nil
                task.months = months > 0 ? months : nil
            }
            tasks.append(task)
        }
        let result = VehicleCode(model: model, tasks: tasks)
        guard reader.offset == reader.bytes.count, try result.encode() == code else { throw StoreIssue.invalid }
        return result
    }

    private static func append(_ value: UInt64, to bytes: inout [UInt8]) {
        var remaining = value
        while remaining >= 128 {
            bytes.append(UInt8(remaining & 127) | 128)
            remaining >>= 7
        }
        bytes.append(UInt8(remaining))
    }

    private struct Reader {
        let bytes: [UInt8]
        var offset = 0

        mutating func byte() throws -> UInt8 {
            guard offset < bytes.count else { throw StoreIssue.invalid }
            defer { offset += 1 }
            return bytes[offset]
        }
        mutating func label() throws -> String {
            let length = Int(try byte())
            guard (1...64).contains(length), offset + length <= bytes.count,
                  let text = String(bytes: bytes[offset..<(offset + length)], encoding: .utf8),
                  VehicleCode.clean(text) == text else { throw StoreIssue.invalid }
            offset += length
            return text
        }
        mutating func integer() throws -> UInt64 {
            var value: UInt64 = 0
            for shift in stride(from: 0, through: 42, by: 7) {
                let digit = try byte()
                value |= UInt64(digit & 127) << shift
                if digit < 128 { return value }
            }
            throw StoreIssue.invalid
        }
    }
}
