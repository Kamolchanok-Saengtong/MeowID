import XCTest
@testable import FacePeek

final class LockRulesTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func testOnlyChosenAppsAreBlocked() {
        var rules = LockRules()
        XCTAssertFalse(rules.blocks(.notes, at: now), "off by default")
        rules.isOn = true
        XCTAssertTrue(rules.blocks(.notes, at: now))
        XCTAssertFalse(rules.blocks(.messages, at: now))
    }

    func testUnlockLastsUntilLockedAgain() {
        var rules = LockRules(isOn: true, apps: [.notes, .photos])
        rules.unlock(.notes)
        XCTAssertFalse(rules.blocks(.notes, at: now))
        XCTAssertTrue(rules.blocks(.photos, at: now), "each app is unlocked separately")
        rules.lockAll()
        XCTAssertTrue(rules.blocks(.notes, at: now))
    }

    func testPauseEndsByItself() {
        var rules = LockRules(isOn: true)
        rules.pausedUntil = now.addingTimeInterval(3600)
        XCTAssertFalse(rules.blocks(.notes, at: now))
        XCTAssertTrue(rules.blocks(.notes, at: now.addingTimeInterval(3600)))
    }
}
