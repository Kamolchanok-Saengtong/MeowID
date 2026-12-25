import XCTest
@testable import FacePeek

final class BlinkTests: XCTestCase {
    /// Feeds eye openings at 15 per second and counts the blinks.
    private func blinks(_ values: [Double], angles: (Int) -> HeadAngles = { _ in HeadAngles() }) -> Int {
        var detector = BlinkDetector()
        var count = 0
        for (i, value) in values.enumerated()
        where detector.add(openness: value, angles: angles(i), time: Double(i) / 15) { count += 1 }
        return count
    }
    private let open = Array(repeating: 0.3, count: 10)

    func testABlinkCounts() {
        XCTAssertEqual(blinks(open + [0.2, 0.1, 0.18] + open), 1)
        XCTAssertEqual(blinks(open + [0.15] + open), 1, "a quick one seen in a single frame")
    }

    func testAPhotoNeverBlinks() {
        let shaky = (0..<200).map { 0.3 + 0.03 * sin(Double($0) * 1.7) }
        XCTAssertEqual(blinks(shaky), 0)
    }

    func testTiltingAPhotoIsNotABlink() {
        XCTAssertEqual(blinks(open + [0.18, 0.18] + open) { HeadAngles(pitch: $0 > 10 ? 0.4 : 0) }, 0)
    }

    func testLongClosedEyesAreNotABlink() {
        XCTAssertEqual(blinks(open + Array(repeating: 0.1, count: 14) + open), 0)
    }
}
