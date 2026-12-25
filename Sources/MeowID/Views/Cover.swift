import AppKit
import SwiftUI

/// The pink screen behind the camera window after the Mac starts. Just for fun:
/// it never touches the real login, and it always goes away by itself.
@MainActor
final class Cover {
    /// Whatever goes wrong, the desktop is back after this many seconds.
    static let longest = 60.0

    static var isWanted: Bool {
        get { UserDefaults.standard.bool(forKey: "faceScreen") }
        set { UserDefaults.standard.set(newValue, forKey: "faceScreen") }
    }

    private var panels: [NSPanel] = []
    private var timer: Task<Void, Never>?

    func show(onTimeout: @escaping @MainActor () -> Void) {
        hide()
        panels = NSScreen.screens.map { screen in
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            // Below the camera window, the menu bar and the Touch ID prompt, so all of them stay usable.
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.hasShadow = false
            panel.backgroundColor = NSColor(Theme.background)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.contentView = NSHostingView(rootView: CoverView())
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            return panel
        }
        timer = Task {
            try? await Task.sleep(for: .seconds(Self.longest))
            if !Task.isCancelled { onTimeout() }
        }
    }

    func hide() {
        timer?.cancel()
        timer = nil
        panels.forEach { $0.close() }
        panels = []
    }
}

struct CoverView: View {
    var body: some View {
        VStack {
            Spacer()
            HStack(spacing: 14) {
                PixelSprite(rows: PixelArt.heart)
                Text("press esc or skip to close this any time")
                    .font(Theme.font(13))
                    .foregroundStyle(Theme.faint)
                PixelSprite(rows: PixelArt.heart)
            }
            .padding(.bottom, 120)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}
