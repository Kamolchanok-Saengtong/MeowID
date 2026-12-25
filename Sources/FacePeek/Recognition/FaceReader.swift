import CoreGraphics
import CoreVideo
import Vision

/// The five points used to straighten a face, in pixels with y pointing UP
/// (the way Vision and Core Image measure). "Left" means left in the picture.
struct FacePoints: Equatable, Sendable {
    var leftEye, rightEye, nose, leftMouth, rightMouth: CGPoint
    var all: [CGPoint] { [leftEye, rightEye, nose, leftMouth, rightMouth] }
}

/// What we know about the closest face in one camera frame.
struct FaceReading: Sendable {
    /// 0...1 coordinates with the origin at the TOP left.
    var box: CGRect
    /// Every landmark dot (outline, brows, eyes, nose, lips), same coordinates.
    var dots: [CGPoint]
    var points: FacePoints
    var angles: HeadAngles
    /// Eye height divided by eye width, averaged over both eyes.
    var eyeOpenness: Double

    enum Problem: Equatable, Sendable { case tooFar, turnedAway }

    var problem: Problem? {
        if box.width < 0.16 { return .tooFar }
        if abs(angles.yaw) > 0.4 || abs(angles.roll) > 0.5 { return .turnedAway }
        return nil
    }
}

enum FaceReader {
    static func read(_ frame: CVPixelBuffer) throws -> FaceReading? {
        let handler = VNImageRequestHandler(cvPixelBuffer: frame)
        // The rectangle request measures exact head angles. The landmark request on
        // its own only gives rough 45-degree steps and no nodding at all.
        let finder = VNDetectFaceRectanglesRequest()
        try handler.perform([finder])
        // The biggest face is the person closest to the Mac.
        guard let found = finder.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return nil }
        let request = VNDetectFaceLandmarksRequest()
        request.inputFaceObservations = [found]
        try handler.perform([request])
        guard let face = request.results?.first else { return nil }
        return reading(of: face, angles: found, size: CGSize(width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame)))
    }

    private static func reading(of face: VNFaceObservation, angles: VNFaceObservation, size: CGSize) -> FaceReading? {
        guard let marks = face.landmarks, let all = marks.allPoints,
              let eyeA = marks.leftEye, let eyeB = marks.rightEye,
              let crest = marks.noseCrest, let lips = marks.outerLips else { return nil }

        let eyes = [eyeA, eyeB].map { center($0.pointsInImage(imageSize: size)) }.sorted { $0.x < $1.x }
        let mouth = lips.pointsInImage(imageSize: size).sorted { $0.x < $1.x }
        // The tip of the nose is the lowest point of the bridge line.
        guard let nose = crest.pointsInImage(imageSize: size).min(by: { $0.y < $1.y }),
              let leftMouth = mouth.first, let rightMouth = mouth.last else { return nil }

        let box = face.boundingBox
        return FaceReading(
            box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height),
            dots: all.pointsInImage(imageSize: size).map { CGPoint(x: $0.x / size.width, y: 1 - $0.y / size.height) },
            points: FacePoints(leftEye: eyes[0], rightEye: eyes[1], nose: nose, leftMouth: leftMouth, rightMouth: rightMouth),
            angles: HeadAngles(yaw: angles.yaw?.doubleValue ?? 0, pitch: angles.pitch?.doubleValue ?? 0,
                               roll: angles.roll?.doubleValue ?? 0),
            eyeOpenness: (openness(eyeA.pointsInImage(imageSize: size), along: eyes)
                + openness(eyeB.pointsInImage(imageSize: size), along: eyes)) / 2
        )
    }

    /// Measured along the line between the eyes, so a tilted head doesn't matter.
    private static func openness(_ eye: [CGPoint], along eyes: [CGPoint]) -> Double {
        let dx = eyes[1].x - eyes[0].x, dy = eyes[1].y - eyes[0].y
        let across = eye.map { $0.x * dx + $0.y * dy }, up = eye.map { $0.y * dx - $0.x * dy }
        guard let left = across.min(), let right = across.max(), let low = up.min(), let high = up.max(), right > left else { return 0 }
        return (high - low) / (right - left)
    }

    private static func center(_ points: [CGPoint]) -> CGPoint {
        let n = CGFloat(max(points.count, 1))
        return CGPoint(x: points.reduce(0) { $0 + $1.x } / n, y: points.reduce(0) { $0 + $1.y } / n)
    }
}
