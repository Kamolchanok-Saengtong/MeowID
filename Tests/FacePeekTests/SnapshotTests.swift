import CoreImage
import SwiftUI
import XCTest
@testable import FacePeek

/// Draws the interface over a test photo, for checking by eye:
///   SNAPSHOT_PHOTO=/photo.png SNAPSHOT_DIR=/folder swift test --filter SnapshotTests
@MainActor
final class SnapshotTests: XCTestCase {
    func testRenderInterface() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let photo = environment["SNAPSHOT_PHOTO"], let dir = environment["SNAPSHOT_DIR"] else { throw XCTSkip("Set SNAPSHOT_PHOTO and SNAPSHOT_DIR") }
        let context = CIContext()
        let source = try XCTUnwrap(CIImage(contentsOf: URL(fileURLWithPath: photo)))
        // Pad the photo to 640x480, like a camera frame.
        let scaled = source.transformed(by: CGAffineTransform(scaleX: 480 / source.extent.height, y: 480 / source.extent.height))
        let bounds = CGRect(x: 0, y: 0, width: 640, height: 480)
        let image = scaled.transformed(by: CGAffineTransform(translationX: (640 - scaled.extent.width) / 2, y: 0))
            .composited(over: CIImage(color: .gray).cropped(to: bounds)).cropped(to: bounds)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 480, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
        context.render(image, to: buffer!)
        let reading = try XCTUnwrap(try FaceReader.read(buffer!))
        let xray = XRayRenderer.render(buffer!, using: context)
        let background = try XCTUnwrap(context.createCGImage(image, from: bounds))

        func screen(time: Double, done: Double?, ending: ScanOverlay.Ending, message: String, score: Double) -> some View {
            VStack(spacing: 10) {
                ZStack {
                    Image(decorative: background, scale: 1).resizable().scaleEffect(x: -1)
                    ScanOverlay(reading: reading, xray: xray, time: time, sinceDone: done, ending: ending, still: false)
                }
                .frame(width: 240, height: 180).clipShape(PixelBox(step: 4)).padding(4)
                .background(PixelBox(step: 4).fill(Theme.pink))
                ScanPanel(message: message, isHappy: ending == .welcome, hearts: 8, filled: done == nil ? 5 : 8, score: score, threshold: 0.55)
            }.padding(14).background(Theme.background)
        }
        let sheet = HStack(spacing: 0) {
            screen(time: 0.75, done: nil, ending: .learned, message: "scanning... hold still", score: 0.81)
            screen(time: 0, done: 0.65, ending: .welcome, message: "it's really you!", score: 0.84)
            screen(time: 0, done: 1.9, ending: .welcome, message: "it's really you!", score: 0.84)
            screen(time: 0, done: 0.9, ending: .stranger, message: "who are you?", score: 0.18)
        }
        let rendered = try XCTUnwrap(ImageRenderer(content: sheet).nsImage?.tiffRepresentation)
        let png = try XCTUnwrap(NSBitmapImageRep(data: rendered)?.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("scan.png"))
    }

    /// Needs only SNAPSHOT_DIR: the window without a camera, and the island.
    func testRenderIsland() throws {
        guard let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { throw XCTSkip("Set SNAPSHOT_DIR") }
        let sheet = VStack(spacing: 20) {
            CameraView(model: CameraModel())
            IslandView(name: "friend", notch: nil, isOpen: true).frame(width: 420, height: 100)
            IslandView(name: "friend", notch: CGSize(width: 190, height: 32), isOpen: true).frame(width: 420, height: 100)
        }.background(.gray)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let png = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(renderer.nsImage?.tiffRepresentation))?.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("island.png"))
    }
}
