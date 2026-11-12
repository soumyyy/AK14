import Core
import CoreGraphics
import CoreImage

/// Shared Core Image path for photo adjustments (legacy slides and document layers).
enum PhotoAdjustmentFilter {
    static let context = CIContext(options: [.useSoftwareRenderer: true])

    static func apply(to image: CGImage, adjustments: PhotoAdjustments?) -> CGImage {
        guard let a = adjustments else { return image }
        var ci = CIImage(cgImage: image)
        if a.exposure != 0 {
            ci = ci.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: a.exposure])
        }
        if a.contrast != 0 {
            ci = ci.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1 + a.contrast])
        }
        if a.saturation != 0 {
            ci = ci.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 + a.saturation])
        }
        // A higher source neutral warms the image: positive warmth means warmer (verified on a grey patch).
        if a.warmth != 0 {
            ci = ci.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500 + a.warmth * 1000, y: 0)])
        }
        let extent = ci.extent
        if a.straighten != 0 {
            // Turn about the centre, then zoom until the turned picture covers the original rectangle.
            let radians = -a.straighten * .pi / 180   // Core Image turns counter-clockwise
            let w = extent.width, h = extent.height
            let zoom = abs(cos(radians)) + abs(sin(radians)) * max(w / h, h / w)
            let turn = CGAffineTransform(translationX: extent.midX, y: extent.midY)
                .rotated(by: radians).scaledBy(x: zoom, y: zoom)
                .translatedBy(x: -extent.midX, y: -extent.midY)
            ci = ci.transformed(by: turn).cropped(to: extent)
        }
        return context.createCGImage(ci, from: extent) ?? image
    }
}
