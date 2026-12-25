import AppKit
import SwiftUI

/// A small black pill that grows out of the top of the screen to say hello.
/// On a Mac with a notch it grows out of the notch.
@MainActor
final class Island {
    private static let showTime = 2.4
    private var panel: NSPanel?
    private var timer: Task<Void, Never>?

    func welcome(_ name: String, on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.main else { return }
        close()
        let size = NSSize(width: 420, height: 150)
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        // Never takes clicks or focus away from the app being opened.
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: IslandView(name: name, notch: Self.notch(of: screen), showTime: Self.showTime))
        host.safeAreaRegions = []
        panel.contentView = host
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        self.panel = panel
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: "welcome back, \(name)"])
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.showTime + 0.5))
            if !Task.isCancelled { self?.close() }
        }
    }

    private func close() {
        timer?.cancel()
        panel?.close()
        panel = nil
    }

    private static func notch(of screen: NSScreen) -> CGSize? {
        guard screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        return CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
    }
}

struct IslandView: View {
    let name: String
    let notch: CGSize?
    var showTime = 2.4
    @State var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let top = notch?.height ?? 0
        let small = notch ?? CGSize(width: 90, height: 26)
        let corner: CGFloat = isOpen ? 24 : 12
        HStack(spacing: 12) {
            PixelSprite(rows: PixelArt.catHappy, pixel: 2)
            Text("welcome back, \(name)")
                .font(Theme.font(14, .bold))
                .foregroundStyle(Theme.pink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            PixelSprite(rows: PixelArt.heart, pixel: 2)
        }
        .padding(.horizontal, 20)
        .frame(width: 320, height: 48)
        .padding(.top, top)
        .opacity(isOpen ? 1 : 0)
        .frame(width: isOpen ? 320 : small.width, height: isOpen ? 48 + top : small.height)
        .background(.black)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: notch == nil ? corner : 0, bottomLeadingRadius: corner,
                                          bottomTrailingRadius: corner, topTrailingRadius: notch == nil ? corner : 0))
        // Without a notch the pill fades; with one it melts back into it.
        .opacity(isOpen || (notch != nil && !reduceMotion) ? 1 : 0)
        .padding(.top, notch == nil ? 6 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.3)) { isOpen = true }
            try? await Task.sleep(for: .seconds(showTime))
            withAnimation(.easeInOut(duration: 0.35)) { isOpen = false }
        }
    }
}
