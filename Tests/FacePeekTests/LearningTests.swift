import XCTest
@testable import FacePeek

final class LearningTests: XCTestCase {
    private let me = Embedding([1, 0])
    private let straight = HeadAngles(yaw: 0, pitch: 0.2, roll: 0)

    private func add(_ session: inout LearnSession, _ angles: HeadAngles, times: Int = 3) {
        for _ in 0..<times { session.add(me, angles: angles) }
    }

    func testAllSevenAngles() {
        var session = LearnSession()
        add(&session, straight)
        add(&session, HeadAngles(yaw: -0.4, pitch: 0.2))
        XCTAssertFalse(session.accepts(HeadAngles(yaw: -0.4, pitch: 0.2)), "the second turn must go the other way")
        add(&session, HeadAngles(yaw: 0.4, pitch: 0.2))
        add(&session, HeadAngles(pitch: 0.4))
        add(&session, HeadAngles(pitch: 0.0))
        add(&session, HeadAngles(pitch: 0.2, roll: 0.3))
        XCTAssertNil(session.result)
        add(&session, HeadAngles(pitch: 0.2, roll: -0.3))
        XCTAssertEqual(session.result?.angles.count, 7)
    }

    func testSomeoneElseIsIgnored() {
        var session = LearnSession()
        add(&session, straight)
        for _ in 0..<5 { session.add(Embedding([0, 1]), angles: HeadAngles(yaw: 0.4, pitch: 0.2)) }
        XCTAssertEqual(session.step, .turn)
    }

    func testAStepNeverGetsStuck() {
        var session = LearnSession()
        add(&session, straight)
        XCTAssertFalse(session.accepts(straight))
        for _ in 0..<LearnSession.checksBeforeAnything { session.countCheck() }
        add(&session, straight)
        XCTAssertEqual(session.step, .turnOther)
        XCTAssertFalse(session.accepts(straight), "the next step starts strict again")
    }

    func testSkippingKeepsTheRest() {
        var session = LearnSession()
        session.skip()
        XCTAssertEqual(session.step, .straight, "straight can't be skipped")
        add(&session, straight)
        for _ in 0..<3 { session.skip() }
        XCTAssertEqual(session.result?.angles.count, 1)
    }

    func testMemoryIsEncryptedAndComesBack() throws {
        FaceMemory.neverAskForPassword()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let memory = FaceMemory(file: folder.appending(path: "face.bin"), service: "com.facepeek.tests")
        defer { memory.forget(); try? FileManager.default.removeItem(at: folder) }

        XCTAssertFalse(memory.exists)
        try memory.save(KnownFace(angles: [Embedding([1, 0])]))
        var second = KnownFace(angles: [Embedding([0.6, 0.8]), Embedding([0, 1])])
        second.setStrictness(0.7)
        try memory.save(second)
        XCTAssertEqual(try memory.load(), second)

        let text = String(decoding: try Data(contentsOf: memory.file), as: UTF8.self)
        XCTAssertFalse(text.contains("0.6"), "numbers must not be readable in the file")
        memory.forget()
        XCTAssertThrowsError(try memory.load())
    }

    func testStrictnessCanNeverBeTurnedOff() {
        var known = KnownFace(angles: [Embedding([1, 0])])
        known.setStrictness(0)
        XCTAssertEqual(known.strictness, 0.45)
    }

    func testScoreUsesTheClosestAngle() {
        let known = KnownFace(angles: [Embedding([1, 0]), Embedding([0, 1])])
        XCTAssertEqual(known.score(Embedding([0, 5])), 1, accuracy: 1e-6)
        XCTAssertEqual(known.score(Embedding([-1, 0])), 0, accuracy: 1e-6)
    }
}
