import CoreGraphics
import CoreImage
import Foundation
import Vision

/// Lifts the subject out of a photo so it can be used as a sticker or stood in front of a title.
/// The user's own friends make better stickers than any library.
enum SubjectCutout {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    // Vision takes a few hundred milliseconds, and the editor redraws a slide on every nudge.
    nonisolated(unsafe) private static let cache = NSCache<NSString, CGImage>()

    /// The subject on clear, the same size as `image`, with a white edge `edge` pixels wide.
    /// Nil when Vision finds nothing to lift, or lifts so much that it is not a subject.
    static func lift(_ image: CGImage, edge: CGFloat, key: String) -> CGImage? {
        let cacheKey = "\(key)-\(image.width)x\(image.height)-\(Int(edge))" as NSString
        if let hit = cache.object(forKey: cacheKey) { return hit }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) else { return nil }
        let photo = CIImage(cgImage: image), mask = CIImage(cvPixelBuffer: buffer)
        let share = coverage(mask, mask.extent)
        guard share > (edge > 0 ? 0.05 : 0.008), share < 0.88 else { return nil }
        // A sticker sliced flat down one side looks like a mistake; the foot of the frame is allowed.
        if edge > 0 {
            let e = mask.extent, strip = max(2, e.width * 0.01)
            let sides = [CGRect(x: e.minX, y: e.minY, width: strip, height: e.height), CGRect(x: e.maxX - strip, y: e.minY, width: strip, height: e.height)]
            guard sides.allSatisfy({ coverage(mask, $0) < 0.06 }) else { return nil }
        }
        let clear = CIImage(color: .clear).cropped(to: photo.extent)
        var out = photo.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: mask])
        if edge > 0 {
            let white = CIImage(color: .white).cropped(to: photo.extent)
            let grown = mask.clampedToExtent().applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: edge])
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(0.8, edge * 0.12)]).cropped(to: photo.extent)
            let paper = white.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: grown])
            out = out.composited(over: paper)
        }
        guard let lifted = context.createCGImage(out, from: photo.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else { return nil }
        cache.setObject(lifted, forKey: cacheKey)
        return lifted
    }

    private static func coverage(_ mask: CIImage, _ area: CGRect) -> Double {
        let average = mask.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: area)])
        var pixel = [Float](repeating: 0, count: 4)
        context.render(average, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
        return Double(pixel[0])
    }
}
