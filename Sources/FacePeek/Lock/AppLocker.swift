import AppKit
import os

/// Hides locked apps the moment they open, until the owner is recognized.
/// macOS announces every app switch, so nothing runs in between.
@MainActor
final class AppLocker {
    static let relockDelay: TimeInterval = 5 * 60

    private(set) var rules: LockRules
    /// Called when a locked app was opened and hidden.
    var onBlocked: (LockableApp) -> Void = { _ in }

    private let defaults: UserDefaults
    private let log = Logger(subsystem: "com.facepeek.app", category: "lock")
    private var relockTimers: [LockableApp: Timer] = [:]
    private var resumeTimer: Timer?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        rules = LockRules()
        rules.isOn = defaults.bool(forKey: "lockOn")
        if let saved = defaults.stringArray(forKey: "lockedApps") {
            rules.apps = Set(saved.compactMap(LockableApp.init))
        }
    }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            center.addObserver(self, selector: #selector(appCameForward), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(appLeft), name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(appQuit), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(lockEverything), name: NSWorkspace.willSleepNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(lockEverything), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        // After a restart, macOS may have reopened a locked app before us.
        let inFront = LockableApp.allCases.first { rules.blocks($0, at: Date()) && running($0)?.isActive == true }
        hideBlockedApps()
        if let inFront { onBlocked(inFront) }
    }

    // MARK: Controls

    func turnOn() {
        rules.isOn = true
        resume()
        save()
    }

    /// Teaching a face for the first time switches the lock on.
    func turnOnIfNeverChosen() {
        if defaults.object(forKey: "lockOn") == nil { turnOn() }
    }

    func turnOff() {
        rules.isOn = false
        rules.pausedUntil = nil
        resumeTimer?.invalidate()
        save()
        log.notice("lock off")
    }

    func pause(for seconds: TimeInterval) {
        rules.pausedUntil = Date().addingTimeInterval(seconds)
        resumeTimer?.invalidate()
        resumeTimer = Timer.scheduledTimer(timeInterval: seconds + 0.1, target: self, selector: #selector(resumeAfterPause), userInfo: nil, repeats: false)
        log.notice("lock paused")
    }

    func resume() {
        resumeTimer?.invalidate()
        rules.pausedUntil = nil
        rules.lockAll()
        hideBlockedApps()
        log.notice("lock on")
    }

    func setLocked(_ locked: Bool, _ app: LockableApp) {
        if locked { rules.apps.insert(app) } else { rules.apps.remove(app) }
        rules.lock(app)
        save()
        hideBlockedApps()
    }

    /// Shows an app after its owner was recognized.
    func release(_ app: LockableApp) {
        rules.unlock(app)
        scheduleRelock(app)
        log.notice("released \(app.name, privacy: .public)")
        guard let running = running(app), let url = running.bundleURL else { return }
        running.unhide()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private func save() {
        defaults.set(rules.isOn, forKey: "lockOn")
        defaults.set(rules.apps.map(\.rawValue), forKey: "lockedApps")
    }

    // MARK: Watching

    private func app(in note: Notification) -> LockableApp? {
        let running = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        return running?.bundleIdentifier.flatMap(LockableApp.init)
    }

    private func running(_ app: LockableApp) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.rawValue).first
    }

    @objc private func appCameForward(_ note: Notification) {
        guard let app = app(in: note) else { return }
        if rules.blocks(app, at: Date()) {
            log.notice("blocked \(app.name, privacy: .public)")
            hide(app)
            onBlocked(app)
        } else if running(app)?.isActive == true {
            relockTimers[app]?.invalidate()
        }
    }

    @objc private func appLeft(_ note: Notification) {
        if let app = app(in: note), rules.unlocked.contains(app) { scheduleRelock(app) }
    }

    @objc private func appQuit(_ note: Notification) {
        guard let app = app(in: note) else { return }
        relockTimers[app]?.invalidate()
        rules.lock(app)
    }

    @objc private func lockEverything() {
        rules.lockAll()
        hideBlockedApps()
    }

    @objc private func resumeAfterPause() { resume() }

    private func scheduleRelock(_ app: LockableApp) {
        relockTimers[app]?.invalidate()
        relockTimers[app] = Timer.scheduledTimer(timeInterval: Self.relockDelay, target: self,
                                                 selector: #selector(relock), userInfo: app.rawValue, repeats: false)
    }

    @objc private func relock(_ timer: Timer) {
        guard let app = (timer.userInfo as? String).flatMap(LockableApp.init), running(app)?.isActive != true else { return }
        rules.lock(app)
        hideBlockedApps()
    }

    private func hideBlockedApps() {
        for app in LockableApp.allCases where rules.blocks(app, at: Date()) { hide(app) }
    }

    /// An app that is still launching can ignore the first request, so keep
    /// asking for a few seconds.
    private func hide(_ app: LockableApp) {
        running(app)?.hide()
        Task {
            for _ in 0..<30 {
                try? await Task.sleep(for: .milliseconds(100))
                guard rules.blocks(app, at: Date()), let running = running(app) else { return }
                if !running.isHidden { running.hide() }
            }
        }
    }
}
