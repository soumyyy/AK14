import Core
import CoreGraphics
import Foundation

/// The surface under a whole carousel. A slide background of "ground:<name>[:<hex>]" draws one slice of it, and
/// every pattern repeats inside 1080 px so it carries on across a cut.
enum StyleGround {
    static func draw(_ spec: String, slide: Int, canvas: CGRect, rng: inout SeededRandom, ctx: CGContext) {
        let parts = spec.split(separator: ":").map(String.init)
        let name = parts.count > 1 ? parts[1] : "paper"
        let tint = parts.count > 2 ? hex(parts[2]) : nil
        let w = canvas.width, h = canvas.height
        func fill(_ c: CGColor) { ctx.setFillColor(c); ctx.fill(canvas) }
        switch name {
        case "kraft":
            fill(tint ?? CGColor(srgbRed: 0.757, green: 0.604, blue: 0.424, alpha: 1))
            texture(ctx, canvas, alpha: 0.11, rng: &rng)
            // Kraft board is flecked, not flat.
            for _ in 0..<420 {
                let x = CGFloat(rng.range(0, w)), y = CGFloat(rng.range(0, h)), length = CGFloat(rng.range(4, 16)), a = CGFloat(rng.range(0, .pi))
                ctx.setStrokeColor(rng.bool() ? CGColor(srgbRed: 0.42, green: 0.29, blue: 0.16, alpha: 0.22) : CGColor(srgbRed: 1, green: 0.93, blue: 0.8, alpha: 0.24))
                ctx.setLineWidth(1.3); ctx.move(to: CGPoint(x: x, y: y)); ctx.addLine(to: CGPoint(x: x + cos(a) * length, y: y + sin(a) * length)); ctx.strokePath()
            }
        case "dots":
            fill(tint ?? CGColor(srgbRed: 0.969, green: 0.953, blue: 0.918, alpha: 1)); texture(ctx, canvas, alpha: 0.05, rng: &rng)
            ctx.setFillColor(CGColor(srgbRed: 0.3, green: 0.34, blue: 0.4, alpha: 0.26))
            for x in stride(from: CGFloat(20), to: w, by: 40) { for y in stride(from: CGFloat(20), to: h, by: 40) { ctx.fillEllipse(in: CGRect(x: x - 2.4, y: y - 2.4, width: 4.8, height: 4.8)) } }
        case "gingham":
            fill(CGColor(srgbRed: 1, green: 0.985, blue: 0.96, alpha: 1))
            let c = tint ?? CGColor(srgbRed: 0.86, green: 0.33, blue: 0.36, alpha: 1), step: CGFloat = 54
            ctx.setFillColor(c.copy(alpha: 0.36)!)
            for x in stride(from: CGFloat(0), to: w, by: step * 2) { ctx.fill(CGRect(x: x, y: 0, width: step, height: h)) }
            for y in stride(from: CGFloat(0), to: h, by: step * 2) { ctx.fill(CGRect(x: 0, y: y, width: w, height: step)) }
            texture(ctx, canvas, alpha: 0.05, rng: &rng)
        case "flat": fill(tint ?? CGColor(gray: 1, alpha: 1))
        default:
            fill(tint ?? CGColor(srgbRed: 0.957, green: 0.937, blue: 0.898, alpha: 1)); texture(ctx, canvas, alpha: 0.07, rng: &rng)
        }
    }

    private static func texture(_ ctx: CGContext, _ canvas: CGRect, alpha: CGFloat, rng: inout SeededRandom) {
        let n = StyleLayer.noise(width: Int(canvas.width / 2), height: Int(canvas.height / 2), blurPasses: 1, rng: &rng)
        ctx.saveGState(); ctx.setBlendMode(.multiply); ctx.setAlpha(alpha); ctx.interpolationQuality = .medium
        ctx.draw(n, in: canvas); ctx.restoreGState()
    }
    static func hex(_ s: String) -> CGColor? {
        let v = s.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard v.count == 6, let n = UInt32(v, radix: 16) else { return nil }
        return CGColor(srgbRed: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
    }
}
