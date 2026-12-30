import Core
import CoreGraphics
import Foundation

/// The ground under a card is drawn from that card's own photo: its strongest hue, laid down as a
/// deep mat or a pale tint. A print matted in its own colour reads as designed; the same print on
/// white reads as leftover space. Deterministic for a given photo, so rerenders stay identical.
enum GroundTone {
    /// `tone:<assetID>:<deep|light>`, written by the composer for single-photo cards.
    static func parse(_ raw: String) -> (asset: AssetID, deep: Bool)? {
        let parts = raw.split(separator: ":")
        guard parts.count == 3, parts[0] == "tone" else { return nil }
        return (AssetID(rawValue: String(parts[1])), parts[2] != "light")
    }

    static func color(_ raw: String, photos: [AssetID: PhotoRecord], sourceFolder: URL) -> CGColor? {
        color(raw, photos: photos) { sourceFolder.appending(path: $0.sourceRelativePaths[0]) }
    }
    static func color(_ raw: String, photos: [AssetID: PhotoRecord], source: (PhotoRecord) -> URL) -> CGColor? {
        guard let (asset, deep) = parse(raw), let record = photos[asset],
              let image = try? CarouselRenderer.decodeCropped(source(record),
                                                              record: record, crop: UnitRect(x: 0, y: 0, width: 1, height: 1),
                                                              frame: CGSize(width: 64, height: 64)) else { return nil }
        return color(of: image, deep: deep)
    }

    static func color(of image: CGImage, deep: Bool) -> CGColor {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        // Hue as a circular mean weighted by how colourful each pixel is, so a green hillside or a
        // blue arcade sets the tone rather than the grey sky between them.
        var x = 0.0, y = 0.0, weight = 0.0, saturation = 0.0
        if drawn {
            for i in stride(from: 0, to: pixels.count, by: 4) {
                let (h, s, v) = hsv(Double(pixels[i]) / 255, Double(pixels[i + 1]) / 255, Double(pixels[i + 2]) / 255)
                let w = s * v
                x += cos(h * 2 * .pi) * w; y += sin(h * 2 * .pi) * w
                weight += w; saturation += s
            }
        }
        let count = Double(side * side)
        let meanSaturation = saturation / count
        let hue = (atan2(y, x) / (2 * .pi) + 1).truncatingRemainder(dividingBy: 1)
        // How strongly one hue dominates (0 = evenly spread or grey).
        let focus = weight > 0 ? (x * x + y * y).squareRoot() / weight : 0
        let colourful = meanSaturation * focus
        let (r, g, b): (Double, Double, Double)
        if deep {
            // A near-black mat with the photo's hue; greys fall back to warm charcoal.
            (r, g, b) = colourful < 0.04 ? (0.15, 0.14, 0.13) : rgb(hue, min(0.42, max(0.18, colourful * 2.2)), 0.19)
        } else {
            (r, g, b) = colourful < 0.04 ? (0.93, 0.92, 0.90) : rgb(hue, min(0.16, max(0.07, colourful * 0.8)), 0.93)
        }
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    private static func hsv(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let maxV = max(r, g, b), minV = min(r, g, b), delta = maxV - minV
        guard delta > 1e-6 else { return (0, 0, maxV) }
        var h: Double
        if maxV == r { h = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
        else if maxV == g { h = (b - r) / delta + 2 }
        else { h = (r - g) / delta + 4 }
        h /= 6; if h < 0 { h += 1 }
        return (h, maxV > 0 ? delta / maxV : 0, maxV)
    }

    private static func rgb(_ h: Double, _ s: Double, _ v: Double) -> (Double, Double, Double) {
        let i = Int(h * 6) % 6, f = h * 6 - floor(h * 6)
        let p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
        switch i {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}
