import SwiftUI

/// Converts 0...1 camera coordinates to the mirrored, cropped-to-fill preview.
struct FrameMapping {
    let view: CGSize
    var frameAspect: CGFloat = 4.0 / 3.0

    func point(_ p: CGPoint) -> CGPoint {
        let height = max(view.height, view.width / frameAspect)
        let width = height * frameAspect
        return CGPoint(x: (1 - p.x) * width - (width - view.width) / 2, y: p.y * height - (height - view.height) / 2)
    }

    func rect(_ r: CGRect) -> CGRect {
        let a = point(CGPoint(x: r.maxX, y: r.minY)), b = point(CGPoint(x: r.minX, y: r.maxY))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
}

/// Everything drawn on top of the camera: brackets, x-ray sweep, dots and confetti.
struct ScanOverlay: View {
    enum Ending { case welcome, learned, stranger }

    let reading: FaceReading?
    let xray: XRayImage?
    let time: Double
    /// Seconds since the scan finished, or nil while scanning.
    let sinceDone: Double?
    var ending: Ending = .learned
    /// The cat peeks in and blinks, to show what to do.
    var askForBlink = false
    let still: Bool

    var body: some View {
        Canvas { context, realSize in
            // Drawn as if 360 points tall, then shrunk to fit the small window.
            var context = context
            let scale = realSize.height / 360
            context.scaleBy(x: scale, y: scale)
            let size = CGSize(width: realSize.width / scale, height: 360)
            let map = FrameMapping(view: size)
            if let sinceDone {
                drawEnding(in: context, size: size, time: sinceDone)
            } else if let reading {
                if let xray { drawXRay(xray, reading: reading, in: context, size: size, map: map) }
                drawBrackets(around: map.rect(reading.box).insetBy(dx: -18, dy: -24), in: context,
                             color: xray == nil ? Theme.pink : .white)
                if askForBlink {
                    let closed = !still && time.truncatingRemainder(dividingBy: 1.4) < 0.3
                    PixelArt.draw(closed ? PixelArt.catBlink : PixelArt.cat, in: context,
                                  at: CGPoint(x: size.width / 2 - 48, y: size.height - 60), pixel: 6)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawXRay(_ xray: XRayImage, reading: FaceReading, in context: GraphicsContext, size: CGSize, map: FrameMapping) {
        let area = CGRect(origin: .zero, size: size)
        // The line glides down and up; the part above it is shown as an x-ray.
        let sweep = still ? 1 : (1 - cos(time * 2 * .pi / 2.6)) / 2
        let lineY = (area.minY + area.height * sweep).rounded()

        var inside = context
        inside.clip(to: Path(CGRect(x: area.minX, y: area.minY, width: area.width, height: lineY - area.minY)))
        var flipped = inside
        flipped.translateBy(x: area.midX * 2, y: 0)
        flipped.scaleBy(x: -1, y: 1)
        flipped.draw(Image(decorative: xray.image, scale: 1).interpolation(.none),
                     in: map.rect(CGRect(x: 0, y: 0, width: 1, height: 1)))
        for y in stride(from: area.minY, to: area.maxY, by: 8) {
            inside.fill(Path(CGRect(x: area.minX, y: y, width: area.width, height: 2)), with: .color(.white.opacity(0.12)))
        }
        for dot in reading.dots {
            let p = map.point(dot)
            inside.fill(Path(CGRect(x: (p.x - 2).rounded(), y: (p.y - 2).rounded(), width: 4, height: 4)), with: .color(.white))
        }
        guard !still else { return }
        for (thickness, opacity) in [(22.0, 0.12), (12.0, 0.2), (4.0, 1.0)] {
            context.fill(Path(CGRect(x: area.minX, y: lineY - thickness / 2, width: area.width, height: thickness)),
                         with: .color(Color(red: 1, green: 0.42, blue: 0.68).opacity(opacity)))
        }
    }

    private func drawBrackets(around rect: CGRect, in context: GraphicsContext, color: Color) {
        let t: CGFloat = 5, long: CGFloat = 25
        for right in [false, true] {
            for bottom in [false, true] {
                let x = right ? rect.maxX : rect.minX, y = bottom ? rect.maxY : rect.minY
                context.fill(Path(CGRect(x: right ? x - long : x, y: bottom ? y - t : y, width: long, height: t)), with: .color(color))
                context.fill(Path(CGRect(x: right ? x - t : x, y: bottom ? y - long : y, width: t, height: long)), with: .color(color))
            }
        }
    }

    private func drawEnding(in context: GraphicsContext, size: CGSize, time: Double) {
        let settled = still ? 1 : min(time / 0.25, 1)
        if ending == .welcome {
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.background.opacity(0.62 * settled)))
            // Ring first, then the tick, with a small pop at the end.
            let ring = still ? 1 : min(time / 0.5, 1)
            let tick = still ? 1 : min(max((time - 0.5) / 0.25, 0), 1)
            let pop = still || time < 0.75 || time > 0.95 ? 0 : 1.0
            PixelArt.drawTick(in: context, center: CGPoint(x: size.width / 2, y: size.height * 0.36),
                              pixel: 7 + pop, ring: ring, tick: tick)
        }
        // Let the tick finish before the cat and confetti arrive.
        let time = ending == .welcome && !still ? time - 0.7 : time
        guard time > 0 else { return }

        // The cat hops in from below, then bobs gently.
        let pixel: CGFloat = ending == .welcome ? 5 : 7
        let arrive = still ? 1 : min(time / 0.45, 1)
        let overshoot = still ? 0 : sin(arrive * .pi) * 40
        let bob = still || time < 0.45 ? 0 : (sin(time * 5) > 0 ? pixel : 0)
        let catSize = CGSize(width: 16 * pixel, height: 12 * pixel)
        let restY = size.height - catSize.height + pixel
        let y = size.height + (restY - size.height) * arrive - overshoot - bob
        PixelArt.draw(ending == .stranger ? PixelArt.catSad : PixelArt.catHappy, in: context, at: CGPoint(x: (size.width - catSize.width) / 2, y: y), pixel: pixel)

        guard !still, ending != .stranger, time < 2.6 else { return }
        for i in 0..<26 {
            let seed = Double(i)
            let t = time - (seed * 0.37).truncatingRemainder(dividingBy: 1) * 0.5
            guard t > 0 else { continue }
            let angle = -Double.pi / 2 + sin(seed * 12.9) * 1.25
            let speed = 230 + 150 * abs(sin(seed * 4.7))
            let x = size.width / 2 + cos(angle) * speed * t
            let y = size.height - 60 + sin(angle) * speed * t + 150 * t * t
            let rows = [PixelArt.heart, PixelArt.star, PixelArt.sparkle][i % 3]
            // Snap to a grid so the motion looks pixelated too.
            let spot = CGPoint(x: (x / 3).rounded() * 3, y: (y / 3).rounded() * 3)
            PixelArt.draw(rows, in: context, at: spot, pixel: 3)
        }
    }
}
