import SwiftUI

/// Our own hand-drawn pixel pictures. No emoji and no image files.
enum PixelArt {
    static let colors: [Character: Color] = [
        "K": Color(red: 0.36, green: 0.20, blue: 0.28), "W": Color(red: 1, green: 0.97, blue: 0.94),
        "S": Color(red: 0.93, green: 0.85, blue: 0.88), "P": Theme.pink, "p": Color(red: 0.86, green: 0.35, blue: 0.53),
        "Y": Color(red: 1, green: 0.87, blue: 0.48), "C": Theme.cyan, "D": Color(red: 0.93, green: 0.70, blue: 0.79),
    ]

    static let heart = [".pp.pp.", "pPPpPPp", "pPWPPPp", ".pPPPp.", "..pPp..", "...p..."]
    static let emptyHeart = [".DD.DD.", "D..D..D", "D.....D", ".D...D.", "..D.D..", "...D..."]
    static let star = ["..Y..", ".YYY.", "YYWYY", ".YYY.", "..Y.."]
    static let sparkle = [".C.", "CWC", ".C."]

    private static let catTop = [
        "..KK........KK..",
        ".KPPK......KPPK.",
        ".KPWWKKKKKKWWPK.",
        ".KWWWWWWWWWWWWK.",
        "KWWWWWWWWWWWWWWK",
    ]
    private static let catBottom = [
        "KPPWWWWKKWWWWPPK",
        "KPPWWKWKKWKWWPPK",
        "KWWWWWKWWKWWWWSK",
        ".KWWWWWWWWWWWSK.",
        "..KKKKKKKKKKKK..",
    ]
    static let cat = catTop + ["KWWKKWWWWWWKKWWK", "KWWKKWWWWWWKKWWK"] + catBottom
    static let catBlink = catTop + ["KWWWWWWWWWWWWWWK", "KWWKKWWWWWWKKWWK"] + catBottom
    static let catHappy = catTop + ["KWWWKWWWWWWKWWWK", "KWWKWKWWWWKWKWWK"] + catBottom
    static let catSad = catTop + ["KWWWWWWWWWWWWWWK", "KWWKKWWWWWWKKWWK", "KPPWWWWKKWWWWPPK",
                                  "KPPWWWKWWKWWWPPK", "KWWWWWWWWWWWWWSK", ".KWWWWWWWWWWWSK.", "..KKKKKKKKKKKK.."]

    /// A ring that draws itself, then a tick, in square pixels.
    static func drawTick(in context: GraphicsContext, center: CGPoint, pixel: CGFloat, ring: Double, tick: Double) {
        func block(_ x: Double, _ y: Double, _ color: Color) {
            context.fill(Path(CGRect(x: center.x + (x.rounded() - 0.5) * pixel, y: center.y + (y.rounded() - 0.5) * pixel,
                                     width: pixel, height: pixel)), with: .color(color), style: FillStyle(antialiased: false))
        }
        let steps = 160
        for i in 0..<Int(Double(steps) * ring) {
            let angle = Double(i) / Double(steps) * 2 * .pi - .pi / 2
            for radius in [10.0, 9.2] { block(cos(angle) * radius, sin(angle) * radius, Theme.pink) }
        }
        let corners = [(-4.0, 0.0), (-1.0, 3.0), (5.0, -3.0)]
        let lengths = [3.0, 6.0]
        for i in 0..<Int((9 * tick).rounded()) + (tick > 0 ? 1 : 0) {
            let first = Double(i) <= lengths[0]
            let (from, to) = first ? (corners[0], corners[1]) : (corners[1], corners[2])
            let t = first ? Double(i) / lengths[0] : (Double(i) - lengths[0]) / lengths[1]
            let x = from.0 + (to.0 - from.0) * t, y = from.1 + (to.1 - from.1) * t
            block(x, y, Theme.rose)
            block(x, y + 1, Theme.rose)
        }
    }

    static func draw(_ rows: [String], in context: GraphicsContext, at origin: CGPoint, pixel: CGFloat) {
        for (y, row) in rows.enumerated() {
            for (x, symbol) in row.enumerated() {
                guard let color = colors[symbol] else { continue }
                context.fill(Path(CGRect(x: origin.x + CGFloat(x) * pixel, y: origin.y + CGFloat(y) * pixel,
                                         width: pixel, height: pixel)), with: .color(color), style: FillStyle(antialiased: false))
            }
        }
    }

    /// One-color version for the menu bar, which recolors it for light and dark mode.
    @MainActor static let menuBarIcon: NSImage = {
        let rows = ["KK..........KK", "K............K", "..............", "...K......K...", "...K......K...",
                    "..............", "......KK......", "...K......K...", "....KKKKKK....", "..............",
                    "K............K", "KK..........KK"]
        let pixel = 1.25
        let size = NSSize(width: 14 * pixel, height: 12 * pixel)
        let image = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setFill()
            for (y, row) in rows.enumerated() {
                for (x, symbol) in row.enumerated() where symbol == "K" {
                    NSRect(x: Double(x) * pixel, y: Double(y) * pixel, width: pixel, height: pixel).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "FacePeek"
        return image
    }()
}

struct PixelSprite: View {
    let rows: [String]
    var pixel: CGFloat = 3

    var body: some View {
        Canvas { context, _ in PixelArt.draw(rows, in: context, at: .zero, pixel: pixel) }
            .frame(width: CGFloat(rows[0].count) * pixel, height: CGFloat(rows.count) * pixel)
            .accessibilityHidden(true)
    }
}

enum Theme {
    static let background = Color(red: 1, green: 0.91, blue: 0.94)
    static let panel = Color(red: 1, green: 0.97, blue: 0.98)
    static let text = Color(red: 0.42, green: 0.20, blue: 0.30)
    static let faint = Color(red: 0.56, green: 0.33, blue: 0.43)
    static let pink = Color(red: 1, green: 0.72, blue: 0.82)
    /// Darker, for words and ticks on the light background.
    static let rose = Color(red: 0.76, green: 0.24, blue: 0.46)
    static let cyan = Color(red: 0.49, green: 0.95, blue: 1)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// A rectangle with stair-step corners.
struct PixelBox: Shape {
    var step: CGFloat = 4

    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: step * 2, dy: 0))
            .union(Path(rect.insetBy(dx: step, dy: step)))
            .union(Path(rect.insetBy(dx: 0, dy: step * 2)))
    }
}

struct PixelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(11, .bold))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(PixelBox(step: 2).fill(Theme.pink))
            .offset(y: configuration.isPressed ? 2 : 0)
    }
}
