import Foundation
import ServiceManagement

/// Starts FacePeek when the Mac starts; without it nothing is locked after a restart.
@MainActor
enum LoginStart {
    private static let refusedKey = "loginStartRefused"
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        UserDefaults.standard.set(!on, forKey: refusedKey)
    }

    /// Goes together with the lock, unless the owner switched it off.
    static func turnOnIfNotRefused() {
        guard !UserDefaults.standard.bool(forKey: refusedKey),
              [.notRegistered, .notFound].contains(SMAppService.mainApp.status) else { return }
        do { try SMAppService.mainApp.register() } catch { NSLog("FacePeek: start at login failed: %@", "\(error)") }
    }
}
