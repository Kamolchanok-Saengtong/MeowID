import Foundation

/// Apps FacePeek can lock. Finder, System Settings and Terminal are left out on
/// purpose: they are needed to fix or stop FacePeek if something goes wrong.
enum LockableApp: String, CaseIterable, Sendable {
    case notes = "com.apple.Notes"
    case photos = "com.apple.Photos"
    case messages = "com.apple.MobileSMS"
    case notion = "notion.id"

    var name: String {
        switch self {
        case .notes: "Notes"
        case .photos: "Photos"
        case .messages: "Messages"
        case .notion: "Notion"
        }
    }
}

/// Decides whether an app must stay hidden. Pure logic, so it is easy to test.
struct LockRules: Equatable, Sendable {
    var isOn = false
    var apps: Set<LockableApp> = [.notes]
    var pausedUntil: Date?
    /// Apps the owner has opened with their face or Touch ID.
    private(set) var unlocked: Set<LockableApp> = []

    func isPaused(at now: Date) -> Bool { pausedUntil.map { now < $0 } ?? false }
    func isGuarding(at now: Date) -> Bool { isOn && !isPaused(at: now) }

    func blocks(_ app: LockableApp, at now: Date) -> Bool {
        isGuarding(at: now) && apps.contains(app) && !unlocked.contains(app)
    }

    mutating func unlock(_ app: LockableApp) { unlocked.insert(app) }
    mutating func lock(_ app: LockableApp) { unlocked.remove(app) }
    mutating func lockAll() { unlocked = [] }
}
