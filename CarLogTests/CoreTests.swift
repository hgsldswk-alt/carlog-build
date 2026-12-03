import PDFKit
import XCTest
@testable import CarLog

final class CoreTests: XCTestCase {
    private let now = Civil.start(Date(timeIntervalSince1970: 1_800_000_000))

    private func sample(km: Double? = 1_000, date: Date? = nil) -> ServiceTask {
        ServiceTask(title: "Oil service", periodKM: km, months: nil, lastDate: Civil.add(-50, to: self.now), lastKM: 2_000, fixedDate: date)
    }

    func testEarlierOfMileageAndDate() throws {
        var car = Vehicle(name: "One", region: .general)
        car.readings = [Reading(date: Civil.add(-10, to: self.now), km: 2_500), Reading(date: self.now, km: 2_900)]
        car.tasks = [self.sample(date: Civil.add(30, to: self.now))]
        var result = try XCTUnwrap(DueEngine.items([car], on: self.now).first)
        XCTAssertEqual(result.days, 3)
        XCTAssertEqual(result.dateLeft, 30)
        XCTAssertEqual(result.kmLeft, 100)
        car.tasks[0].fixedDate = Civil.add(1, to: self.now)
        result = try XCTUnwrap(DueEngine.items([car], on: self.now).first)
        XCTAssertEqual(result.days, 1)
        car.readings.append(Reading(date: self.now, km: 3_000))
        XCTAssertEqual(DueEngine.items([car], on: self.now).first?.days, 0)
        car.readings.append(Reading(date: self.now, km: 3_300))
        XCTAssertLessThan(DueEngine.items([car], on: self.now).first?.days ?? 0, 0)
    }

    func testOdometerFallsBackToOlderHistory() {
        var car = Vehicle(name: "Old", region: .general)
        car.readings = [
            Reading(date: Civil.add(-200, to: self.now), km: 1_000),
            Reading(date: Civil.add(-100, to: self.now), km: 4_000)
        ]
        XCTAssertEqual(Odometer(car, on: self.now).perDay, 30)
        XCTAssertEqual(Odometer(car, on: self.now).today, 7_000)
    }

    func testOdometerFromLastNinetyDaysAndOneReading() {
        var car = Vehicle(name: "One", region: .general)
        XCTAssertEqual(Odometer(car, on: self.now).today, 0)
        car.records = [LogEntry(date: Civil.add(-3, to: self.now), km: 10_700)]
        XCTAssertEqual(Odometer(car, on: self.now).today, 10_700)
        XCTAssertEqual(Odometer(car, on: self.now).perDay, 0)
        car.readings = [
            Reading(date: Civil.add(-100, to: self.now), km: 500),
            Reading(date: Civil.add(-10, to: self.now), km: 10_000)
        ]
        XCTAssertEqual(Odometer(car, on: self.now).today, 11_000)
        XCTAssertEqual(Odometer(car, on: self.now).perDay, 100)
        car.readings.append(Reading(date: self.now, km: 10_850))
        XCTAssertEqual(Odometer(car, on: self.now).today, 10_850)
    }

    func testSkipAndPostponeKeepLastServiceAndResetOnlyOnCompletion() throws {
        var task = self.sample(date: Civil.add(-3, to: self.now))
        task.months = 6
        let baseline = task.lastDate
        task.skip(on: self.now, at: 3_300)
        XCTAssertEqual(task.lastDate, baseline)
        XCTAssertEqual(task.upcomingKM, 4_300)
        XCTAssertGreaterThan(try XCTUnwrap(task.upcomingDate), self.now)
        task.postpone(by: 500, current: 4_500)
        XCTAssertEqual(task.upcomingKM, 5_000)
        XCTAssertEqual(task.lastDate, baseline)
        task.complete(on: self.now, at: 4_600)
        XCTAssertEqual(task.upcomingKM, 5_600)
        XCTAssertEqual(task.lastDate, self.now)
        XCTAssertNil(task.postponedKM)
    }

    func testUnitsAndFuelEconomy() throws {
        XCTAssertEqual(Distance.mi.asKM(100), 160.9344, accuracy: 0.0001)
        XCTAssertEqual(Distance.mi.fromKM(Distance.mi.asKM(100)), 100, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(Economy.kmL.value(km: 200, liters: 20)), 10, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(Economy.liters100.value(km: 200, liters: 20)), 10, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(Economy.mpgUS.value(km: 160.9344, liters: Volume.us.liters)), 100, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(Economy.mpgUK.value(km: 160.9344, liters: Volume.imperial.liters)), 100, accuracy: 0.0001)
        XCTAssertEqual(Economy.allCases.count, 11)
        XCTAssertTrue(Economy.allCases.allSatisfy { ($0.value(km: 100, liters: 10) ?? 0) > 0 })
        XCTAssertNil(Economy.kmL.value(km: 100, liters: 0))
    }

    func testPartialFillIsIncludedInNextFullTank() throws {
        var car = Vehicle(name: "One", region: .general)
        let end = LogEntry(date: self.now, km: 1_340, liters: 24, fullTank: true)
        car.records = [
            LogEntry(date: Civil.add(-20, to: self.now), km: 1_000, liters: 30, fullTank: true),
            LogEntry(date: Civil.add(-9, to: self.now), km: 1_100, liters: 10, fullTank: false), end
        ]
        XCTAssertEqual(try XCTUnwrap(FuelStats.rates(car, economy: .kmL)[end.id]), 10, accuracy: 0.0001)
    }

    func testJapanesePresetsAndRegionalDefaults() {
        let common = Preset.available(for: .general)
        let japan = Preset.available(for: .japan)
        XCTAssertEqual(common.count, 30)
        XCTAssertEqual(japan.count, 30)
        XCTAssertNil(common.first { $0.id == "shaken" })
        XCTAssertEqual(japan.first { $0.id == "shaken" }?.months, 24)
        XCTAssertEqual(japan.first { $0.id == "japan12" }?.months, 12)
        var garage = Garage(vehicles: [Vehicle(name: "One", region: .japan)])
        let id = garage.vehicles[0].id
        garage.applyPresets(car: id, on: self.now)
        garage.applyPresets(car: id, on: self.now)
        XCTAssertEqual(garage.vehicles[0].tasks.filter { $0.preset == "shaken" }.count, 1)
        XCTAssertEqual(Preferences(region: .japan).economy, .kmL)
        XCTAssertEqual(Preferences(region: .us).distance, .mi)
    }

    func testMultilingualArtworkAndManualOverride() {
        let cases: [(String, Artwork)] = [
            ("Engine OIL", .oil), ("更换机油", .oil), ("機油", .oil), ("エンジンオイル交換", .oil),
            ("換機油濾芯", .filter), ("ミッションオイル交換", .transmission), ("Tyre rotation", .tire),
            ("煞車片", .brake), ("車検", .inspection), ("Wiper blades", .wiper), ("謎の項目", .tools)
        ]
        for (label, expected) in cases {
            XCTAssertEqual(Artwork.resolve(title: label, preset: nil, manual: nil), expected, label)
        }
        XCTAssertEqual(Artwork.resolve(title: "Oil", preset: "oil", manual: "wash"), .wash)
        XCTAssertEqual(Artwork.resolve(title: "Oil", preset: nil, manual: "unknown"), .oil)
    }

    func testOldTaskWithoutArtDecodes() throws {
        let old = [
            "id": UUID().uuidString, "title": "Brake Fluid",
            "lastDate": 789_000_000, "lastKM": 4120, "months": 12
        ] as [String: Any]
        let data = try JSONSerialization.data(withJSONObject: old)
        let task = try JSONDecoder().decode(ServiceTask.self, from: data)
        XCTAssertNil(task.art)
        XCTAssertEqual(task.image, .brake)
    }

    func testVehicleCodeRoundTripAndBoundaries() throws {
        let templates = Preset.available(for: .japan).map { $0.task(on: self.now, km: 0) }
        let model = "スバル Outback"
        let code = try VehicleCode(model: model, tasks: templates).encode()
        XCTAssertTrue(code.hasPrefix("CAR1:"))
        XCTAssertLessThanOrEqual(code.count, 200)
        let decoded = try VehicleCode.decode(code, on: self.now)
        XCTAssertEqual(decoded.model, model)
        XCTAssertEqual(decoded.suggestedRegion, .japan)
        XCTAssertEqual(decoded.tasks.map(\.preset), templates.map(\.preset))
        var custom = self.sample()
        custom.title = "Custom service"
        custom.periodKM = 8_046.72
        custom.months = 7
        let variant = try VehicleCode(model: "Outback", tasks: [custom]).encode()
        let readBack = try VehicleCode.decode(variant, on: self.now)
        XCTAssertEqual(try XCTUnwrap(readBack.tasks.first?.periodKM), 8_046.72, accuracy: 0.000001)
        XCTAssertEqual(readBack.tasks.first?.months, 7)
        for illegal in ["OTHER:" + code, "CAR1:", "CAR1:abcd=", "CAR1: AA\nAA", code + "xy",
                        "CAR1:" + String(repeating: "a", count: 196), "CAR1:_wEwAA"] {
            XCTAssertThrowsError(try VehicleCode.decode(illegal, on: self.now), illegal)
        }
        XCTAssertThrowsError(try VehicleCode(model: "Outback<script>", tasks: []).encode())
        XCTAssertThrowsError(try VehicleCode(model: "Outback", tasks: Array(repeating: custom, count: 33)).encode())
        XCTAssertThrowsError(try VehicleCode(model: "Outback", tasks: Array(repeating: custom, count: 25)).encode())
    }

    func testSamplesAndAdditionalCarGate() {
        var access = Access()
        XCTAssertTrue(access.canAdd(vehicleCount: 0))
        XCTAssertFalse(access.canAdd(vehicleCount: 1))
        for action in Sample.allCases {
            XCTAssertTrue(access.consume(action))
            XCTAssertFalse(access.consume(action))
        }
        access.pro = true
        XCTAssertTrue(access.canAdd(vehicleCount: 1))
        XCTAssertTrue(access.consume(.pdf))
        access.pro = false
        XCTAssertFalse(access.consume(.pdf))
    }

    func testMilestonesTriggerOnceAndReviewNeedsThreeDays() throws {
        var access = Access()
        var car = Vehicle(name: "One", region: .general)
        let action = ServiceEvent(self.sample())
        car.records = (0..<20).map { index in
            LogEntry(date: Civil.add(-index * 12, to: self.now), km: 5_000, items: [action], onTime: true)
        }
        access.updateMilestones(vehicles: [car], today: self.now)
        XCTAssertEqual(Set(access.queuedMilestones), [.twenty, .sixMonths])
        access.queuedMilestones = []
        access.updateMilestones(vehicles: [car], today: self.now)
        XCTAssertTrue(access.queuedMilestones.isEmpty)
        access.coreRecords = 3
        access.registerDay(self.now)
        access.registerDay(self.now)
        access.registerDay(Civil.add(1, to: self.now))
        XCTAssertFalse(access.shouldReview(version: "1.0"))
        access.registerDay(Civil.add(2, to: self.now))
        XCTAssertTrue(access.shouldReview(version: "1.0"))
        access.reviewVersion = "1.0"
        XCTAssertFalse(access.shouldReview(version: "1.0"))
    }

    func testBackupIncludesPhotosAndExcludesEntitlements() throws {
        var car = Vehicle(name: "One", region: .general)
        car.tasks = [self.sample()]
        car.records = [LogEntry(date: self.now, km: 2_000, items: [ServiceEvent(car.tasks[0])], photos: [Data([1, 2, 3])])]
        let garage = Garage(vehicles: [car])
        let data = try JSONEncoder().encode(Backup(garage))
        XCTAssertEqual(try Backup.read(data), garage)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("access"))
    }

    @MainActor
    func testPDFPaginationAndA4Format() throws {
        var car = Vehicle(name: "Test", region: .general)
        car.records = (0..<55).map { index in
            LogEntry(date: Civil.add(-index, to: self.now), km: 2_000, items: [ServiceEvent(self.sample())])
        }
        let pdf = try XCTUnwrap(PDFDocument(data: ReportFiles.pdf(car: car, prefs: Preferences(region: .general), date: self.now)))
        XCTAssertGreaterThan(pdf.pageCount, 1)
        let page = try XCTUnwrap(pdf.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(page.width, 595.28, accuracy: 0.02)
        XCTAssertEqual(page.height, 841.89, accuracy: 0.02)
    }
}
