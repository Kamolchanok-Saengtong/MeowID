import CoreImage
import CoreML
import XCTest
@testable import FacePeek

final class RecognitionTests: XCTestCase {
    func testAlignmentUndoesTurnScaleAndMove() {
        let messy = CGAffineTransform(translationX: 200, y: -40).rotated(by: 0.4).scaledBy(x: 2.5, y: 2.5)
        let points = FaceAligner.target.map { $0.applying(messy) }
        let fix = FaceAligner.transform(from: points)
        for (point, goal) in zip(points, FaceAligner.target) {
            XCTAssertEqual(point.applying(fix).x, goal.x, accuracy: 0.001)
            XCTAssertEqual(point.applying(fix).y, goal.y, accuracy: 0.001)
        }
    }

    func testSimilarity() {
        let a = Embedding([3, 0]), b = Embedding([0, 2])
        XCTAssertEqual(a.similarity(to: a), 1, accuracy: 1e-6)
        XCTAssertEqual(a.similarity(to: b), 0, accuracy: 1e-6)
        XCTAssertEqual(a.similarity(to: Embedding([-1, 0])), -1, accuracy: 1e-6)
    }

    func testScanFinishesAfterEnoughSamples() {
        var scan = ScanSession()
        for _ in 0..<7 { scan.add(Embedding([1, 0])) }
        XCTAssertNil(scan.result)
        scan.add(Embedding([1, 0]))
        XCTAssertEqual(scan.result, Embedding([1, 0]))
    }

    func testScanRestartsForADifferentPerson() {
        var scan = ScanSession()
        for _ in 0..<5 { scan.add(Embedding([1, 0])) }
        scan.add(Embedding([0, 1]))
        XCTAssertEqual(scan.samples.count, 1)
    }

    func testScanForgivesShortGapsOnly() {
        var scan = ScanSession()
        scan.add(Embedding([1, 0]))
        for _ in 0..<ScanSession.missesAllowed { scan.miss() }
        XCTAssertEqual(scan.samples.count, 1)
        scan.miss()
        XCTAssertEqual(scan.samples.count, 0)
    }

    func testBlankPictureHasNoFace() throws {
        var frame: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 480, kCVPixelFormatType_32BGRA, nil, &frame)
        XCTAssertNil(try FaceReader.read(XCTUnwrap(frame)))
    }

    /// Runs the whole pipeline on real photos and prints how similar they are:
    ///   PHOTO_DIR=/folder/of/photos swift test --filter testPhotoSimilarities
    func testPhotoSimilarities() async throws {
        guard let dir = ProcessInfo.processInfo.environment["PHOTO_DIR"] else { throw XCTSkip("Set PHOTO_DIR to compare photos") }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let compiled = try await MLModel.compileModel(at: root.appendingPathComponent("Models/SFace.mlpackage"))
        let encoder = try FaceEncoder(modelURL: compiled)
        let context = CIContext()
        var results: [(String, Embedding)] = []
        for file in try FileManager.default.contentsOfDirectory(atPath: dir).sorted() {
            guard let image = CIImage(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(file)) else { continue }
            var frame: CVPixelBuffer?
            CVPixelBufferCreate(nil, Int(image.extent.width), Int(image.extent.height), kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &frame)
            context.render(image, to: frame!)
            guard let reading = try FaceReader.read(frame!) else { print("no face in \(file)"); continue }
            print("ANGLES \(file) \(reading.angles) eyes \(reading.eyeOpenness)")
            let face = try XCTUnwrap(FaceAligner.align(frame!, points: reading.points, using: context))
            results.append((file, try encoder.embedding(for: face)))
        }
        for (i, a) in results.enumerated() {
            for b in results[(i + 1)...] { print("SIM \(a.0) vs \(b.0): \(String(format: "%.3f", a.1.similarity(to: b.1)))") }
        }
    }
}
