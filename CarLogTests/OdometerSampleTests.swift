import XCTest
@testable import CarLog

final class OdometerSampleTests: XCTestCase {
    private struct Fixture: Decodable {
        let image: String
        let expected: Double
        let unit: Distance
    }

    func testActualOdometerPhotosReachFiveOutOfSix() async throws {
        let resources = Bundle(for: Self.self)
        guard let manifest = resources.url(forResource: "odometer-samples", withExtension: "json") else {
            throw XCTSkip("Add the real dashboard photo set and odometer-samples.json to the test resources.")
        }
        let fixtures = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: manifest))
        XCTAssertGreaterThanOrEqual(fixtures.count, 6)
        guard fixtures.count >= 6 else { return }
        var accepted = 0
        for fixture in fixtures {
            let name = fixture.image as NSString
            let image = try XCTUnwrap(resources.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension))
            let values = await ImageInput.recognize(try Data(contentsOf: image))
            if let best = values.first, abs(best.number - fixture.expected) <= 0.5,
               best.unit == nil || best.unit == fixture.unit {
                accepted += 1
            } else {
                let readings = values.map { String($0.number) }.joined(separator: ", ")
                print(fixture.image + " expected " + String(fixture.expected) + " got " + readings)
            }
        }
        XCTAssertGreaterThanOrEqual(Double(accepted) / Double(fixtures.count), 5.0 / 6.0)
    }
}
