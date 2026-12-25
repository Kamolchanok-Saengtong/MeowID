import AppKit

/// The menu bar menu. Anything that weakens the lock asks for Touch ID first;
/// making it stronger never does.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private let locker: AppLocker
    private let openWindow: @MainActor () -> Void
    private let greet: @MainActor () -> Void

    init(locker: AppLocker, openWindow: @escaping @MainActor () -> Void, greet: @escaping @MainActor () -> Void) {
        self.locker = locker
        self.openWindow = openWindow
        self.greet = greet
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let rules = locker.rules
        let locker = locker

        if !rules.isOn {
            add("Lock is off").isEnabled = false
            add("Turn Lock On") {
                locker.turnOn()
                LoginStart.turnOnIfNotRefused()
            }
        } else {
            if let until = rules.pausedUntil, rules.isPaused(at: Date()) {
                add("Lock is paused until \(until.formatted(date: .omitted, time: .shortened))").isEnabled = false
                add("Resume Now") { locker.resume() }
            } else {
                add("Lock is on").isEnabled = false
                add("Pause for 1 Hour...") { Self.ifOwner("pause the app lock") { locker.pause(for: 3600) } }
            }
            add("Turn Lock Off...") { Self.ifOwner("turn off the app lock") { locker.turnOff() } }
        }

        let apps = NSMenu()
        apps.autoenablesItems = false
        for app in LockableApp.allCases {
            let locked = rules.apps.contains(app)
            let item = add(app.name, to: apps) {
                if locked && rules.isOn {
                    Self.ifOwner("stop locking \(app.name)") { locker.setLocked(false, app) }
                } else {
                    locker.setLocked(!locked, app)
                }
            }
            item.state = locked ? .on : .off
        }
        add("Locked Apps").submenu = apps

        menu.addItem(.separator())
        add("Open Camera", action: openWindow)
        // Only for fun, not a lock, so switching it off never needs Touch ID.
        add("Face Screen at Startup") {
            Cover.isWanted.toggle()
            if Cover.isWanted { LoginStart.turnOnIfNotRefused() }
        }.state = Cover.isWanted ? .on : .off
        add("Try Face Screen Now", action: greet)
        let startsAtLogin = LoginStart.isOn
        add("Start at Login") {
            if startsAtLogin && rules.isOn {
                Self.ifOwner("stop starting at login") { Self.startAtLogin(false) }
            } else {
                Self.startAtLogin(!startsAtLogin)
            }
        }.state = startsAtLogin ? .on : .off
        menu.addItem(.separator())
        if rules.isGuarding(at: Date()) {
            add("Quit FacePeek...") { Self.ifOwner("quit and stop locking apps") { NSApp.terminate(nil) } }
        } else {
            add("Quit FacePeek") { NSApp.terminate(nil) }
        }
    }

    private static func startAtLogin(_ on: Bool) {
        do { try LoginStart.set(on) } catch { NSAlert(error: error).runModal() }
    }

    private static func ifOwner(_ reason: String, _ action: @escaping @MainActor () -> Void) {
        Task { if await OwnerCheck.confirm(reason) { action() } }
    }

    @discardableResult
    private func add(_ title: String, to target: NSMenu? = nil, action: (@MainActor () -> Void)? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action == nil ? nil : #selector(run(_:)), keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)])
        item.target = self
        item.representedObject = action.map(Action.init)
        (target ?? menu).addItem(item)
        return item
    }

    @objc private func run(_ sender: NSMenuItem) { (sender.representedObject as? Action)?.run() }

    private final class Action {
        let run: @MainActor () -> Void
        init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    }
}
