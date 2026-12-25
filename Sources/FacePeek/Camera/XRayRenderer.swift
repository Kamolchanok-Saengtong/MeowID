import CoreGraphics
import CoreImage

/// A chunky pink pixel version of the whole camera picture.
struct XRayImage: @unchecked Sendable { // CGImage never changes after it is made.
    let image: CGImage
}

enum XRayRenderer {
    /// Every x-ray pixel covers this many camera pixels.
    static let pixelSize: CGFloat = 5

    /// Light stays light and dark stays dark: inverting, like a real x-ray, makes faces look scary.
    static func render(_ frame: CVPixelBuffer, using context: CIContext) -> XRayImage? {
        let picture = CIImage(cvPixelBuffer: frame)
            .transformed(by: CGAffineTransform(scaleX: 1 / pixelSize, y: 1 / pixelSize))
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.15])
            .applyingFilter("CIFalseColor", parameters: [
                "inputColor0": CIColor(red: 0.86, green: 0.42, blue: 0.62),
                "inputColor1": CIColor(red: 1, green: 0.95, blue: 0.97),
            ])
        return context.createCGImage(picture, from: picture.extent.integral).map(XRayImage.init)
    }
}
