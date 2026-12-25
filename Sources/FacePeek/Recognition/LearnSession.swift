import Foundation

struct HeadAngles: Equatable, Sendable {
    /// Radians: turning left/right, nodding up/down, tilting towards a shoulder.
    var yaw = 0.0, pitch = 0.0, roll = 0.0
}

/// Guides the owner through 7 head angles. Pure logic, no camera needed.
struct LearnSession: Sendable {
    enum Step: Int, CaseIterable, Sendable {
        case straight, turn, turnOther, up, down, tilt, tiltOther

        var instruction: String {
            switch self {
            case .straight: "look straight at me"
            case .turn: "turn your head a little"
            case .turnOther: "now turn the other way"
            case .up: "chin up a little"
            case .down: "chin down a little"
            case .tilt: "tilt your head sideways"
            case .tiltOther: "tilt it the other way"
            }
        }
    }

    static let samplesPerStep = 3
    /// Every angle must still look like the person who started.
    static let samePersonMinimum = 0.3

    /// Camera checks (about 10 per second) before a step gets easier, then accepts anything.
    static let checksBeforeEasier = 25
    static let checksBeforeAnything = 60

    private(set) var finished: [Embedding] = []
    private(set) var stepIndex = 0
    private var samples: [Embedding] = []
    private var sampleAngles: [HeadAngles] = []
    /// How the head sits when looking straight; cameras are often above eye level.
    private var rest = HeadAngles()
    /// Which way the first turn, nod or tilt went, so the second must go the other way.
    private var direction = 0.0
    private var checks = 0

    var step: Step? { Step(rawValue: stepIndex) }
    var result: KnownFace? { step == nil ? KnownFace(angles: finished) : nil }

    func accepts(_ angles: HeadAngles) -> Bool {
        // Heads and cameras differ, so nobody should get stuck on one angle.
        if step != .straight, step != nil, checks >= Self.checksBeforeAnything { return true }
        let ease = checks >= Self.checksBeforeEasier ? 0.5 : 1
        let yaw = angles.yaw - rest.yaw, pitch = angles.pitch - rest.pitch, roll = angles.roll - rest.roll
        switch step {
        case .straight: return abs(angles.yaw) < 0.2 && abs(angles.roll) < 0.2
        case .turn: return abs(yaw) > 0.22 * ease
        case .turnOther: return yaw * -direction > 0.22 * ease
        case .up: return abs(pitch) > 0.08 * ease
        case .down: return pitch * -direction > 0.08 * ease
        case .tilt: return abs(roll) > 0.15 * ease
        case .tiltOther: return roll * -direction > 0.15 * ease
        case nil: return false
        }
    }

    /// Call once per camera check that shows a face.
    mutating func countCheck() { checks += 1 }

    mutating func add(_ embedding: Embedding, angles: HeadAngles) {
        guard let step, accepts(angles) else { return }
        if let first = finished.first, first.similarity(to: embedding) < Self.samePersonMinimum { return }
        // Swinging through to the opposite side starts this step over.
        if let previous = sampleAngles.last, [.turn, .up, .tilt].contains(step),
           offset(previous, step) * offset(angles, step) < 0 {
            samples = []
            sampleAngles = []
        }
        samples.append(embedding)
        sampleAngles.append(angles)
        guard samples.count >= Self.samplesPerStep, let average = Embedding.average(samples) else { return }

        if step == .straight {
            let n = Double(sampleAngles.count)
            rest = HeadAngles(yaw: sampleAngles.map(\.yaw).reduce(0, +) / n,
                              pitch: sampleAngles.map(\.pitch).reduce(0, +) / n,
                              roll: sampleAngles.map(\.roll).reduce(0, +) / n)
        }
        direction = offset(angles, step) < 0 ? -1 : 1
        finished.append(average)
        advance()
    }

    /// For an angle that is uncomfortable. Looking straight can't be skipped.
    mutating func skip() {
        guard let step, step != .straight else { return }
        // The opposite angle needs a first direction, so both are skipped together.
        if [.turn, .up, .tilt].contains(step) { stepIndex += 1 }
        advance()
    }

    private mutating func advance() {
        stepIndex += 1
        checks = 0
        samples = []
        sampleAngles = []
    }

    private func offset(_ angles: HeadAngles, _ step: Step) -> Double {
        switch step {
        case .straight: 0
        case .turn, .turnOther: angles.yaw - rest.yaw
        case .up, .down: angles.pitch - rest.pitch
        case .tilt, .tiltOther: angles.roll - rest.roll
        }
    }
}
