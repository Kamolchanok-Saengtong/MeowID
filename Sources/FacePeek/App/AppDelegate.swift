import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = CameraModel()
    private let locker = AppLocker()
    private let island = Island()
    private let cover = Cover()
    private var statusItem: NSStatusItem?
    private var statusMenu: StatusMenu?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        FaceMemory.neverAskForPassword()

        let statusMenu = StatusMenu(locker: locker, openWindow: { [weak self] in self?.openWindow() },
                                    greet: { [weak self] in self?.greet() })
        self.statusMenu = statusMenu
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = PixelArt.menuBarIcon
        item.menu = statusMenu.menu
        statusItem = item

        model.onLearned = { [weak self] in
            guard let self else { return }
            locker.turnOnIfNeverChosen()
            if locker.rules.isOn { LoginStart.turnOnIfNotRefused() }
        }
        model.onWelcome = { [weak self] in
            guard let self else { return }
            island.welcome(model.name, on: window?.screen)
            // One of the sounds that come with macOS. To change it without a rebuild:
            // defaults write com.facepeek.app sound Glass
            NSSound(named: UserDefaults.standard.string(forKey: "sound") ?? "Funk")?.play()
        }
        model.onGreeted = { [weak self] in self?.window?.close() }
        model.onRelease = { [weak self] app in
            self?.window?.close()
            self?.locker.release(app)
        }
        locker.onBlocked = { [weak self] app in self?.openWindow(unlocking: app) }
        locker.start()
        if locker.rules.isOn { LoginStart.turnOnIfNotRefused() }

        // Starting quietly at login shouldn't switch the camera on.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        // The Mac may be slow to start everything, so a recent start counts too.
        if Cover.isWanted, atLogin || ProcessInfo.processInfo.systemUptime < 300, model.canGreet {
            greet()
        } else if !atLogin && window == nil {
            openWindow()
        }
    }

    /// The face screen after the Mac starts. If it can't scan, it doesn't appear.
    private func greet() {
        guard model.canGreet else { openWindow(); return }
        cover.show { [weak self] in self?.window?.close() }
        openWindow(greeting: true)
    }

    /// Opening the app again (e.g. from Finder) shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openWindow()
        return false
    }

    private func openWindow(unlocking app: LockableApp? = nil, greeting: Bool = false) {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: CameraView(model: model)))
            window.title = "FacePeek"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.backgroundColor = NSColor(Theme.background)
            window.appearance = NSAppearance(named: .aqua)
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.delegate = self
            window.center()
            self.window = window
        }
        if app != nil || greeting { window?.level = .floating }
        model.open(unlocking: app, greeting: greeting)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        cover.hide()
        model.close()
        // Dropping the window frees the preview's memory too.
        window = nil
    }
}
