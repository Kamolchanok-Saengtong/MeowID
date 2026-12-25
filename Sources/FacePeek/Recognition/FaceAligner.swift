import CoreImage
import CoreVideo

/// Turns, scales and crops a face so the eyes, nose and mouth always land on the
/// same spots. The model was trained on faces lined up exactly like this.
enum FaceAligner {
    static let size = 112

    /// Standard positions in the 112x112 picture, with y pointing up.
    static let target: [CGPoint] = [
        CGPoint(x: 38.2946, y: 112 - 51.6963),
        CGPoint(x: 73.5318, y: 112 - 51.5014),
        CGPoint(x: 56.0252, y: 112 - 71.7366),
        CGPoint(x: 41.5493, y: 112 - 92.3655),
        CGPoint(x: 70.7299, y: 112 - 92.2041),
    ]

    /// Best-fit move + rotate + scale (never stretch) taking `points` to `target`.
    static func transform(from points: [CGPoint], to target: [CGPoint] = target) -> CGAffineTransform {
        let n = CGFloat(points.count)
        let p0 = CGPoint(x: points.map(\.x).reduce(0, +) / n, y: points.map(\.y).reduce(0, +) / n)
        let t0 = CGPoint(x: target.map(\.x).reduce(0, +) / n, y: target.map(\.y).reduce(0, +) / n)
        var dot: CGFloat = 0, cross: CGFloat = 0, spread: CGFloat = 0
        for (p, t) in zip(points, target) {
            let px = p.x - p0.x, py = p.y - p0.y, tx = t.x - t0.x, ty = t.y - t0.y
            dot += px * tx + py * ty
            cross += px * ty - py * tx
            spread += px * px + py * py
        }
        guard spread > 0 else { return .identity }
        let a = dot / spread, b = cross / spread
        return CGAffineTransform(a: a, b: b, c: -b, d: a,
                                 tx: t0.x - a * p0.x + b * p0.y, ty: t0.y - b * p0.x - a * p0.y)
    }

    static func align(_ frame: CVPixelBuffer, points: FacePoints, using context: CIContext) -> CVPixelBuffer? {
        var result: CVPixelBuffer?
        let options = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, size, size, kCVPixelFormatType_32BGRA, options, &result)
        guard let result else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let face = CIImage(cvPixelBuffer: frame).transformed(by: transform(from: points.all))
            .composited(over: CIImage(color: .black).cropped(to: bounds))
        context.render(face, to: result, bounds: bounds, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return result
    }
}
