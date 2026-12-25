import Foundation

/// Collects several good looks at one face. Pure logic, no camera needed.
struct ScanSession: Sendable {
    static let samplesNeeded = 8
    /// Looks in one scan must clearly be the same person.
    static let samePersonMinimum = 0.5
    /// Bad frames in a row (blinks, blur) we forgive before starting over.
    static let missesAllowed = 18

    private(set) var samples: [Embedding] = []
    private var misses = 0

    /// The averaged face, once there are enough samples.
    var result: Embedding? { samples.count >= Self.samplesNeeded ? Embedding.average(samples) : nil }

    mutating func add(_ embedding: Embedding) {
        misses = 0
        guard result == nil else { return }
        if let average = Embedding.average(samples), average.similarity(to: embedding) < Self.samePersonMinimum {
            samples = [] // Someone else stepped in.
        }
        samples.append(embedding)
    }

    mutating func miss() {
        guard result == nil else { return }
        misses += 1
        if misses > Self.missesAllowed { samples = [] }
    }
}
