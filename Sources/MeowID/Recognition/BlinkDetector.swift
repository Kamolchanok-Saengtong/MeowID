import Foundation

/// Spots a natural blink: both eyes narrow for a moment, then open again while
/// the head stays still. A printed or on-screen photo can't do that. A video can,
/// so this stops simple tricks, not determined ones.
struct BlinkDetector: Sendable {
    /// Compared with this person's normal eye opening.
    static let closedBelow = 0.72
    static let openAbove = 0.85
    static let longestBlink = 0.8
    /// Wiggling a photo changes the eye shape too, but it also changes the head angle.
    static let headMovementAllowed = 0.14

    private var recent: [Double] = []
    private var lastOpen = HeadAngles()
    private var closedSince: Double?
    /// The narrowest the eyes got, compared with normal. Helps when tuning.
    private(set) var narrowest = 1.0

    /// Returns true on the frame where a blink ends.
    mutating func add(openness: Double, angles: HeadAngles, time: Double) -> Bool {
        guard recent.count >= 6 else {
            remember(openness)
            lastOpen = angles
            return false
        }
        let normal = recent.sorted()[recent.count / 2]
        guard normal > 0 else { return false }
        let ratio = openness / normal
        narrowest = min(narrowest, ratio)

        if ratio < Self.closedBelow {
            // Closed frames stay out of `recent`, so they can't become "normal".
            let since = closedSince ?? time
            closedSince = since
            if time - since > Self.longestBlink {
                // Too long for a blink: start learning this face's normal again.
                recent = []
                closedSince = nil
            }
            return false
        }
        remember(openness)
        guard ratio > Self.openAbove else { return false }
        defer { closedSince = nil; lastOpen = angles }
        guard let closedSince else { return false }
        let moved = max(abs(angles.yaw - lastOpen.yaw), abs(angles.pitch - lastOpen.pitch), abs(angles.roll - lastOpen.roll))
        return time - closedSince <= Self.longestBlink && moved <= Self.headMovementAllowed
    }

    private mutating func remember(_ openness: Double) {
        recent.append(openness)
        if recent.count > 25 { recent.removeFirst() }
    }
}
