import Core
import CoreGraphics
import CoreText
import Foundation

/// Everything a style pins on the page, drawn in code: papers, tapes, stamps, letters, doodles and
/// die-cut stickers. All of it is original vector work, so there is no asset licence to carry.
///
/// A sticker layer names its art in `assetID` ("art-washi-stripe"), its words in `string` (lines split by "|")
/// and its colour in `stickerTint`.
public enum StyleArt {
    public static let prefix = "art-"
    public static func handles(_ id: String?) -> Bool { id?.hasPrefix(prefix) == true }

    /// A drawn sticker on clear, for a picker.
    public static func thumbnail(_ name: String, side: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let s = CGFloat(side)
        let shape: CGSize = name.hasPrefix("washi") ? CGSize(width: 0.9, height: 0.26) : name == "underline" ? CGSize(width: 0.9, height: 0.24)
            : name == "clip" ? CGSize(width: 0.34, height: 0.88) : name == "pin" ? CGSize(width: 0.6, height: 0.84) : CGSize(width: 0.88, height: 0.88)
        draw(prefix + name, in: ctx, rect: CGRect(x: s * (1 - shape.width) / 2, y: s * (1 - shape.height) / 2, width: s * shape.width, height: s * shape.height),
             text: nil, tint: nil, fontID: nil, seed: 11)
        return ctx.makeImage()
    }

    /// Draws into `rect`, whose origin is Core Graphics' bottom left. Art may cast a shadow outside it.
    static func draw(_ id: String, in ctx: CGContext, rect: CGRect, text: String?, tint: CGColor?, fontID: String?, seed: UInt64) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setLineCap(.round); ctx.setLineJoin(.round)
        var pen = Pen(ctx: ctx, w: rect.width, h: rect.height, lines: (text ?? "").split(separator: "|", omittingEmptySubsequences: false).map(String.init),
                      tint: tint, fontID: fontID, rng: SeededRandom(seed: seed == 0 ? 7 : seed))
        let name = String(id.dropFirst(prefix.count))
        switch name {
        case _ where name.hasPrefix("washi"): pen.washi(name)
        case _ where name.hasPrefix("sheet"): pen.sheet(name)
        case "sticky": pen.sticky()
        case "postmark": pen.postmark()
        case "postage": pen.postage()
        case "ticket": pen.ticket()
        case "tag": pen.tag()
        case "letters": pen.letters()
        case "label": pen.label()
        case "receipt": pen.receipt()
        case "clip": pen.clip()
        case "pin": pen.pin()
        case "pushpin": pen.pushpin()
        case "barcode": pen.barcode()
        case "airmail": pen.airmail()
        case "sprockets": pen.sprockets()
        case "checker": pen.checker()
        case "trail": pen.trail()
        case "viewfinder": pen.viewfinder()
        case "swatches": pen.swatches()
        case "heart", "star", "sparkle", "arrow", "ring", "underline", "squiggle", "burst": pen.doodle(name)
        case "daisy", "sun", "cloud", "smiley", "cherry", "butterfly", "leaf", "bolt": pen.sticker(name)
        default: break
        }
        ctx.restoreGState()
    }
}

extension StyleArt {
    static func perforated(_ r: CGRect, hole: CGFloat) -> CGPath { Pen.perforated(r, hole: hole) }
}

/// Draws with a top-left origin inside a w × h box.
private struct Pen {
    let ctx: CGContext
    let w: CGFloat, h: CGFloat
    let lines: [String]
    let tint: CGColor?, fontID: String?
    var rng: SeededRandom

    var box: CGRect { CGRect(x: 0, y: 0, width: w, height: h) }
    func ink(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    func line(_ index: Int) -> String { lines.indices.contains(index) ? lines[index] : "" }
    func fill(_ path: CGPath, _ color: CGColor) { ctx.addPath(path); ctx.setFillColor(color); ctx.fillPath() }
    func stroke(_ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        ctx.addPath(path); ctx.setStrokeColor(color); ctx.setLineWidth(width); ctx.strokePath()
    }
    func shadowed(_ blur: CGFloat = 14, _ drop: CGFloat = 5, _ alpha: CGFloat = 0.26, _ body: () -> Void) {
        ctx.saveGState()
        // Shadow offsets ignore the current transform, so "down" is negative here even in a flipped space.
        ctx.setShadow(offset: CGSize(width: 0, height: -drop), blur: blur, color: CGColor(gray: 0, alpha: alpha))
        body()
        ctx.restoreGState()
    }
    func clipped(_ path: CGPath, _ body: () -> Void) { ctx.saveGState(); ctx.addPath(path); ctx.clip(); body(); ctx.restoreGState() }

    /// One line of type fitted inside `r`, centred on its real glyph bounds.
    func type(_ string: String, _ font: String, in r: CGRect, _ color: CGColor, size: CGFloat? = nil, tracking: CGFloat = 0, align: CGFloat = 0.5) {
        guard !string.isEmpty else { return }
        StyleType.draw(string, fontID: font, size: size ?? r.height, tracking: tracking, color: color, in: r, align: align, flipped: true, ctx: ctx)
    }

    // MARK: Paper

    mutating func torn(_ r: CGRect, amp: CGFloat, step: CGFloat = 14, edges: Set<Int> = [0, 1, 2, 3]) -> CGPath {
        let p = CGMutablePath()
        let corners = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
        p.move(to: corners[0])
        for e in 0..<4 {
            let a = corners[e], b = corners[(e + 1) % 4]
            let length = hypot(b.x - a.x, b.y - a.y), n = max(2, Int(length / step))
            let normal = CGPoint(x: -(b.y - a.y) / length, y: (b.x - a.x) / length)
            var drift: CGFloat = 0
            if edges.contains(e) {
                for i in 1..<n {
                    drift = min(1, max(0, drift + CGFloat(rng.range(-0.45, 0.45))))
                    let t = CGFloat(i) / CGFloat(n) + CGFloat(rng.range(-0.2, 0.2)) / CGFloat(n), d = drift * amp
                    p.addLine(to: CGPoint(x: a.x + (b.x - a.x) * t + normal.x * d, y: a.y + (b.y - a.y) * t + normal.y * d))
                }
            }
            p.addLine(to: b)
        }
        p.closeSubpath()
        return p
    }

    mutating func sheet(_ name: String) {
        let isTorn = name.contains("torn")
        let path = isTorn ? torn(box, amp: min(w, h) * 0.035) : CGPath(rect: box, transform: nil)
        let base = tint ?? ink(0xFBF8F0)
        if isTorn {
            // The white core of the paper shows along a tear.
            shadowed(16, 5, 0.22) { fill(path, ink(0xFFFFFF)) }
            let inner = box.insetBy(dx: min(w, h) * 0.014, dy: min(w, h) * 0.014)
            fill(torn(inner, amp: min(w, h) * 0.03), base)
        } else { shadowed(16, 5, 0.22) { fill(path, base) } }
        clipped(path) {
            if name.contains("grid") {
                let grid = CGMutablePath(), step: CGFloat = 27
                for x in stride(from: step, to: w, by: step) { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: h)) }
                for y in stride(from: step, to: h, by: step) { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: w, y: y)) }
                stroke(grid, ink(0x6F86A8, 0.42), 1.4)
            } else if name.contains("lined") {
                let rules = CGMutablePath()
                for y in stride(from: CGFloat(58), to: h, by: 38) { rules.move(to: CGPoint(x: 0, y: y)); rules.addLine(to: CGPoint(x: w, y: y)) }
                stroke(rules, ink(0x6F9BC4, 0.5), 1.6)
                let margin = CGMutablePath(); margin.move(to: CGPoint(x: 60, y: 0)); margin.addLine(to: CGPoint(x: 60, y: h))
                stroke(margin, ink(0xD8675E, 0.55), 1.8)
            } else if name.contains("gingham") {
                ctx.setFillColor(ink(0xFFFFFF, 0.55))
                let step: CGFloat = 34
                for x in stride(from: CGFloat(0), to: w, by: step * 2) { ctx.fill(CGRect(x: x, y: 0, width: step, height: h)) }
                for y in stride(from: CGFloat(0), to: h, by: step * 2) { ctx.fill(CGRect(x: 0, y: y, width: w, height: step)) }
            }
        }
        if name.contains("holes") {
            for y in stride(from: h * 0.1, to: h * 0.95, by: max(60, h * 0.2)) {
                fill(CGPath(ellipseIn: CGRect(x: 16, y: y, width: 20, height: 20), transform: nil), CGColor(gray: 0, alpha: 0.16))
            }
        }
    }

    mutating func washi(_ name: String) {
        let base = tint ?? ink(0xE9C46A)
        let p = CGMutablePath(), teeth = 6
        p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: 0))
        for i in 1...teeth { p.addLine(to: CGPoint(x: w - (i % 2 == 0 ? 0 : CGFloat(rng.range(4, 9))), y: h * CGFloat(i) / CGFloat(teeth))) }
        p.addLine(to: CGPoint(x: 0, y: h))
        for i in 1...teeth { p.addLine(to: CGPoint(x: i % 2 == 0 ? 0 : CGFloat(rng.range(4, 9)), y: h - h * CGFloat(i) / CGFloat(teeth))) }
        p.closeSubpath()
        shadowed(6, 2, 0.16) { fill(p, base.copy(alpha: name.contains("clear") ? 0.42 : 0.86) ?? base) }
        clipped(p) {
            if name.contains("stripe") {
                let s = CGMutablePath()
                for x in stride(from: -h, to: w + h, by: 20) { s.move(to: CGPoint(x: x, y: h)); s.addLine(to: CGPoint(x: x + h, y: 0)) }
                stroke(s, ink(0xFFFFFF, 0.55), 7)
            } else if name.contains("dots") {
                for (row, y) in stride(from: h * 0.25, to: h, by: h * 0.5).enumerated() {
                    for x in stride(from: row % 2 == 0 ? 12 : 26, to: w, by: 28) {
                        fill(CGPath(ellipseIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10), transform: nil), ink(0xFFFFFF, 0.7))
                    }
                }
            } else if name.contains("check") {
                let s = h / 3
                for row in 0..<3 { for col in 0..<Int(w / s + 1) where (row + col) % 2 == 0 {
                    ctx.setFillColor(ink(0xFFFFFF, 0.5)); ctx.fill(CGRect(x: CGFloat(col) * s, y: CGFloat(row) * s, width: s, height: s))
                } }
            }
            ctx.setFillColor(ink(0xFFFFFF, 0.16)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h * 0.4))
        }
    }

    mutating func sticky() {
        let base = tint ?? ink(0xFFE66D)
        let p = CGMutablePath()
        p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: 0))
        p.addQuadCurve(to: CGPoint(x: w * 0.985, y: h * 0.985), control: CGPoint(x: w * 1.0, y: h * 0.6))
        p.addQuadCurve(to: CGPoint(x: 0, y: h * 0.965), control: CGPoint(x: w * 0.5, y: h * 1.0))
        p.closeSubpath()
        shadowed(18, 9, 0.24) { fill(p, base) }
        clipped(p) {
            let g = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 0.07), CGColor(gray: 0, alpha: 0), CGColor(gray: 1, alpha: 0.14)] as CFArray, locations: [0, 0.22, 1])!
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
        }
        words(in: box.insetBy(dx: w * 0.12, dy: h * 0.18), font: fontID ?? "font-gochihand", ink(0x2B2B33), leading: 1.0, align: 0.1)
    }

    /// Stacks the lines, all at the size at which the longest still fits.
    func words(in r: CGRect, font: String, _ color: CGColor, leading: CGFloat = 1.05, align: CGFloat = 0.5) {
        let shown = lines.filter { !$0.isEmpty }
        guard !shown.isEmpty else { return }
        let row = min(r.height / CGFloat(shown.count), r.height * 0.42)
        let size = shown.map { StyleType.fittingSize($0, fontID: font, size: row * 0.92, tracking: 0, width: r.width) }.min()!
        let step = size * leading, top = r.midY - step * CGFloat(shown.count) / 2
        for (i, s) in shown.enumerated() {
            type(s, font, in: CGRect(x: r.minX, y: top + step * CGFloat(i), width: r.width, height: step), color, size: size, align: align)
        }
    }

    // MARK: Post and print

    func ringText(_ string: String, radius: CGFloat, centre: CGPoint, size: CGFloat, font: String, color: CGColor, from start: CGFloat) {
        // Clockwise from `start` radians (0 = right, y down), one glyph at a time.
        var angle = start
        for ch in string {
            let s = String(ch), advance = StyleType.width(s, fontID: font, size: size, tracking: size * 0.12)
            let half = advance / 2 / radius
            angle += half
            ctx.saveGState()
            ctx.translateBy(x: centre.x + cos(angle) * radius, y: centre.y + sin(angle) * radius)
            ctx.rotate(by: angle + .pi / 2)
            if ch != " " {
                StyleType.draw(s, fontID: font, size: size, tracking: 0, color: color, in: CGRect(x: -size, y: -size / 2, width: size * 2, height: size), align: 0.5, flipped: true, baselineCap: true, ctx: ctx)
            }
            ctx.restoreGState()
            angle += half
        }
    }

    mutating func postmark() {
        let color = tint ?? ink(0x2D3A5E, 0.82)
        let d = min(h, w * 0.56), c = CGPoint(x: d / 2 + 4, y: h / 2), r = d / 2 - 6
        stroke(CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil), color, d * 0.022)
        stroke(CGPath(ellipseIn: CGRect(x: c.x - r * 0.64, y: c.y - r * 0.64, width: r * 1.28, height: r * 1.28), transform: nil), color, d * 0.014)
        let place = line(0).uppercased()
        let size = r * 0.24, width = StyleType.width(place, fontID: "font-inter@700", size: size, tracking: 0) + CGFloat(place.count) * size * 0.12
        ringText(place, radius: r * 0.82, centre: c, size: size, font: "font-inter@700", color: color, from: -.pi / 2 - width / (r * 0.82) / 2)
        type(line(1).uppercased(), "font-inter@700", in: CGRect(x: c.x - r * 0.56, y: c.y - r * 0.27, width: r * 1.12, height: r * 0.3), color)
        type(line(2), "font-inter@600", in: CGRect(x: c.x - r * 0.4, y: c.y + r * 0.08, width: r * 0.8, height: r * 0.24), color)
        let waves = CGMutablePath()
        for i in 0..<5 {
            let y = c.y + (CGFloat(i) - 2) * r * 0.34
            var x = c.x + sqrt(max(0, r * r - pow(y - c.y, 2))) + 8
            waves.move(to: CGPoint(x: x, y: y))
            let step = r * 0.3
            var up = true
            while x + step < w {
                waves.addQuadCurve(to: CGPoint(x: x + step, y: y), control: CGPoint(x: x + step / 2, y: y + (up ? -1 : 1) * r * 0.16)); x += step; up.toggle()
            }
        }
        stroke(waves, color, d * 0.018)
    }

    static func perforated(_ r: CGRect, hole: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let nx = max(4, Int(r.width / (hole * 2.6))), ny = max(4, Int(r.height / (hole * 2.6)))
        let sx = r.width / CGFloat(nx), sy = r.height / CGFloat(ny)
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        for i in 0..<nx { let x = r.minX + (CGFloat(i) + 0.5) * sx; p.addLine(to: CGPoint(x: x - hole, y: r.minY)); p.addArc(center: CGPoint(x: x, y: r.minY), radius: hole, startAngle: .pi, endAngle: 0, clockwise: true) }
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        for i in 0..<ny { let y = r.minY + (CGFloat(i) + 0.5) * sy; p.addLine(to: CGPoint(x: r.maxX, y: y - hole)); p.addArc(center: CGPoint(x: r.maxX, y: y), radius: hole, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true) }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        for i in (0..<nx).reversed() { let x = r.minX + (CGFloat(i) + 0.5) * sx; p.addLine(to: CGPoint(x: x + hole, y: r.maxY)); p.addArc(center: CGPoint(x: x, y: r.maxY), radius: hole, startAngle: 0, endAngle: .pi, clockwise: true) }
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        for i in (0..<ny).reversed() { let y = r.minY + (CGFloat(i) + 0.5) * sy; p.addLine(to: CGPoint(x: r.minX, y: y + hole)); p.addArc(center: CGPoint(x: r.minX, y: y), radius: hole, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true) }
        p.closeSubpath()
        return p
    }

    mutating func postage() {
        let base = tint ?? ink(0xC8553D)
        shadowed(8, 3, 0.25) { fill(Pen.perforated(box, hole: w * 0.032), ink(0xFFFDF6)) }
        let inner = box.insetBy(dx: w * 0.09, dy: w * 0.09)
        fill(CGPath(rect: inner, transform: nil), base)
        // Hills under a sun: the one picture every stamp from everywhere has.
        clipped(CGPath(rect: inner, transform: nil)) {
            fill(CGPath(ellipseIn: CGRect(x: w * 0.55, y: h * 0.24, width: w * 0.22, height: w * 0.22), transform: nil), ink(0xFFF3D6))
            for (i, shade) in [0.18, 0.32, 0.5].enumerated() {
                let y = h * (0.52 + CGFloat(i) * 0.13), p = CGMutablePath()
                p.move(to: CGPoint(x: 0, y: y + h * 0.06))
                p.addCurve(to: CGPoint(x: w, y: y), control1: CGPoint(x: w * (0.25 + CGFloat(i) * 0.1), y: y - h * 0.16), control2: CGPoint(x: w * 0.6, y: y + h * 0.16))
                p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.closeSubpath()
                fill(p, CGColor(gray: 0, alpha: shade * 0.55))
            }
        }
        type(line(0).uppercased(), "font-inter@700", in: CGRect(x: w * 0.13, y: h * 0.84, width: w * 0.74, height: h * 0.065), ink(0xFFFDF6), tracking: 1)
        type(line(1), "font-dmserifdisplay", in: CGRect(x: w * 0.14, y: h * 0.11, width: w * 0.36, height: h * 0.14), ink(0xFFFDF6), align: 0)
    }

    mutating func ticket() {
        let base = tint ?? ink(0xF3E3C3), notch = h * 0.11, tear = w * 0.76
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: tear - notch, y: 0))
        p.addArc(center: CGPoint(x: tear, y: 0), radius: notch, startAngle: .pi, endAngle: 0, clockwise: true)
        p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: tear + notch, y: h))
        p.addArc(center: CGPoint(x: tear, y: h), radius: notch, startAngle: 0, endAngle: .pi, clockwise: true)
        p.addLine(to: CGPoint(x: 0, y: h)); p.closeSubpath()
        shadowed(12, 4, 0.24) { fill(p, base) }
        let color = ink(0x7A2E22)
        ctx.saveGState(); ctx.setLineDash(phase: 0, lengths: [7, 8])
        let cut = CGMutablePath(); cut.move(to: CGPoint(x: tear, y: notch + 6)); cut.addLine(to: CGPoint(x: tear, y: h - notch - 4))
        stroke(cut, color.copy(alpha: 0.55)!, 2.4); ctx.restoreGState()
        stroke(CGPath(rect: CGRect(x: h * 0.08, y: h * 0.08, width: tear - h * 0.2, height: h * 0.84), transform: nil), color.copy(alpha: 0.6)!, 2)
        let x = h * 0.18, width = tear - h * 0.4
        type(line(1).uppercased(), "font-inter@600", in: CGRect(x: x, y: h * 0.17, width: width, height: h * 0.13), color, tracking: 2)
        type(line(0), "font-dmserifdisplay", in: CGRect(x: x, y: h * 0.32, width: width, height: h * 0.36), color)
        type(line(2).uppercased(), "font-inter@600", in: CGRect(x: x, y: h * 0.72, width: width, height: h * 0.12), color, tracking: 2)
        ctx.saveGState()
        ctx.translateBy(x: (tear + w) / 2, y: h / 2); ctx.rotate(by: -.pi / 2)
        type(line(3), "font-jetbrainsmono@600", in: CGRect(x: -h * 0.42, y: -(w - tear) * 0.2, width: h * 0.84, height: (w - tear) * 0.4), color)
        ctx.restoreGState()
    }

    mutating func tag() {
        let base = tint ?? ink(0xE4C590), p = CGMutablePath(), nose = h * 0.36
        p.move(to: CGPoint(x: nose, y: 0)); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: nose, y: h)); p.addLine(to: CGPoint(x: 0, y: h * 0.7)); p.addLine(to: CGPoint(x: 0, y: h * 0.3)); p.closeSubpath()
        shadowed(12, 4, 0.26) { fill(p, base) }
        let hole = CGRect(x: nose * 0.42, y: h * 0.4, width: h * 0.2, height: h * 0.2)
        fill(CGPath(ellipseIn: hole.insetBy(dx: -h * 0.06, dy: -h * 0.06), transform: nil), ink(0xB5533C))
        fill(CGPath(ellipseIn: hole, transform: nil), CGColor(gray: 0.15, alpha: 0.75))
        words(in: CGRect(x: nose * 1.35, y: h * 0.16, width: w - nose * 1.6, height: h * 0.68), font: fontID ?? "font-caveatbrush", ink(0x3B2A1C))
    }

    /// A name cut out of magazines, one letter at a time.
    mutating func letters() {
        let word = Array(line(0)), count = CGFloat(max(1, word.count))
        guard !word.isEmpty else { return }
        let fonts = ["font-anton", "font-dmserifdisplay", "font-delagothicone", "font-playfairdisplay@800", "font-bebasneue", "font-unbounded@800", "font-specialelite", "font-abril"]
        let papers: [(UInt32, UInt32)] = [(0xC7372F, 0xFFF4DC), (0xF6E7C8, 0x1E1B18), (0x23395B, 0xF4D35E), (0xF0B7C4, 0x7A1F2B), (0x2F6B4F, 0xFBF3DF),
                                          (0xF2C14E, 0x1E1B18), (0x1E1B18, 0xF6E7C8), (0xB8D8E8, 0x23395B), (0xE8743B, 0xFFF9EC)]
        let cell = min(w / count, h * 1.02)
        var x = (w - cell * count) / 2, last = -1, lastFont = -1
        for ch in word {
            defer { x += cell }
            if ch == " " { continue }
            var paper = Int(rng.next() % UInt64(papers.count)); if paper == last { paper = (paper + 1) % papers.count }; last = paper
            var font = Int(rng.next() % UInt64(fonts.count - 1)); if font == lastFont { font = (font + 1) % (fonts.count - 1) }; lastFont = font
            let tall = h * CGFloat(rng.range(0.8, 0.98)), wide = cell * CGFloat(rng.range(0.94, 1.08))
            ctx.saveGState()
            ctx.translateBy(x: x + cell / 2, y: h / 2 + CGFloat(rng.range(-0.05, 0.05)) * h); ctx.rotate(by: CGFloat(rng.range(-0.1, 0.1)))
            let r = CGRect(x: -wide / 2, y: -tall / 2, width: wide, height: tall)
            func jag() -> CGFloat { CGFloat(rng.range(-0.05, 0.05)) * cell }
            let p = CGMutablePath()
            p.move(to: CGPoint(x: r.minX + jag(), y: r.minY + jag())); p.addLine(to: CGPoint(x: r.maxX + jag(), y: r.minY + jag()))
            p.addLine(to: CGPoint(x: r.maxX + jag(), y: r.maxY + jag())); p.addLine(to: CGPoint(x: r.minX + jag(), y: r.maxY + jag())); p.closeSubpath()
            shadowed(9, 4, 0.34) { fill(p, ink(papers[paper].0)) }
            let glyph = rng.unit() < 0.72 ? String(ch).uppercased() : String(ch).lowercased()
            StyleType.drawGlyph(glyph, fontID: fonts[font], color: ink(papers[paper].1), in: r.insetBy(dx: wide * 0.13, dy: tall * 0.13), ctx: ctx)
            ctx.restoreGState()
        }
    }

    /// An embossed plastic label.
    func label() {
        let base = tint ?? ink(0x1F3A5F)
        shadowed(8, 3, 0.3) { fill(CGPath(roundedRect: box, cornerWidth: 5, cornerHeight: 5, transform: nil), base) }
        fill(CGPath(rect: CGRect(x: 0, y: h * 0.06, width: w, height: h * 0.07), transform: nil), CGColor(gray: 1, alpha: 0.18))
        type(line(0).uppercased(), "font-jetbrainsmono@700", in: box.insetBy(dx: h * 0.4, dy: h * 0.24), ink(0xFFFFFF), tracking: h * 0.12)
    }

    mutating func receipt() {
        let p = CGMutablePath(), teeth = max(6, Int(w / 22))
        p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: h - 12))
        for i in 0..<teeth { let step = w / CGFloat(teeth); p.addLine(to: CGPoint(x: w - step * (CGFloat(i) + 0.5), y: h)); p.addLine(to: CGPoint(x: w - step * CGFloat(i + 1), y: h - 12)) }
        p.closeSubpath()
        shadowed(16, 6, 0.24) { fill(p, ink(0xFCFBF7)) }
        // "Left text\tright text" rows; a row of "-" is a dashed rule; the first row is the heading.
        let color = ink(0x2A2A2A), rows = lines, unit = (h - 60) / CGFloat(max(1, rows.count) + 1)
        for (i, row) in rows.enumerated() {
            let y = 30 + unit * CGFloat(i) + (i > 0 ? unit * 0.6 : 0), r = CGRect(x: w * 0.09, y: y, width: w * 0.82, height: i == 0 ? unit * 1.3 : unit)
            if row == "-" {
                ctx.saveGState(); ctx.setLineDash(phase: 0, lengths: [6, 6])
                let rule = CGMutablePath(); rule.move(to: CGPoint(x: r.minX, y: r.midY)); rule.addLine(to: CGPoint(x: r.maxX, y: r.midY))
                stroke(rule, color.copy(alpha: 0.6)!, 2); ctx.restoreGState(); continue
            }
            let parts = row.split(separator: "\t").map(String.init), size = min(unit * 0.62, w * 0.062)
            if i == 0 { type(row, "font-jetbrainsmono@800", in: r, color, size: size * 1.7); continue }
            if parts.count == 2 {
                type(parts[0], "font-jetbrainsmono@500", in: CGRect(x: r.minX, y: y, width: r.width * 0.66, height: unit), color, size: size, align: 0)
                type(parts[1], "font-jetbrainsmono@700", in: CGRect(x: r.minX + r.width * 0.5, y: y, width: r.width * 0.5, height: unit), color, size: size, align: 1)
            } else { type(row, "font-jetbrainsmono@500", in: r, color, size: size) }
        }
    }

    func clip() {
        let p = CGMutablePath(), t = w * 0.12
        p.move(to: CGPoint(x: w * 0.8, y: h * 0.3)); p.addLine(to: CGPoint(x: w * 0.8, y: h * 0.8))
        p.addArc(center: CGPoint(x: w * 0.5, y: h * 0.8), radius: w * 0.3, startAngle: 0, endAngle: .pi, clockwise: false)
        p.addLine(to: CGPoint(x: w * 0.2, y: h * 0.2))
        p.addArc(center: CGPoint(x: w * 0.42, y: h * 0.2), radius: w * 0.22, startAngle: .pi, endAngle: 0, clockwise: false)
        p.addLine(to: CGPoint(x: w * 0.64, y: h * 0.7))
        p.addArc(center: CGPoint(x: w * 0.52, y: h * 0.7), radius: w * 0.12, startAngle: 0, endAngle: .pi, clockwise: false)
        p.addLine(to: CGPoint(x: w * 0.4, y: h * 0.34))
        shadowed(5, 3, 0.35) { stroke(p, tint ?? ink(0xB88A44), t) }
        stroke(p, ink(0xFFFFFF, 0.35), t * 0.28)
    }
    func pushpin() {
        let base = tint ?? ink(0xD1382C)
        shadowed(8, 8, 0.4) { fill(CGPath(ellipseIn: box.insetBy(dx: w * 0.08, dy: h * 0.08), transform: nil), base) }
        fill(CGPath(ellipseIn: CGRect(x: w * 0.27, y: h * 0.22, width: w * 0.46, height: h * 0.46), transform: nil), CGColor(gray: 1, alpha: 0.2))
        fill(CGPath(ellipseIn: CGRect(x: w * 0.32, y: h * 0.24, width: w * 0.18, height: h * 0.14), transform: nil), CGColor(gray: 1, alpha: 0.65))
    }
    func pin() {
        let r = w / 2 - 4, c = CGPoint(x: w / 2, y: r + 4), p = CGMutablePath()
        p.move(to: CGPoint(x: w / 2, y: h - 2))
        p.addCurve(to: CGPoint(x: c.x - r, y: c.y), control1: CGPoint(x: w * 0.36, y: h * 0.72), control2: CGPoint(x: c.x - r, y: c.y + r * 0.8))
        p.addArc(center: c, radius: r, startAngle: .pi, endAngle: 0, clockwise: false)
        p.addCurve(to: CGPoint(x: w / 2, y: h - 2), control1: CGPoint(x: c.x + r, y: c.y + r * 0.8), control2: CGPoint(x: w * 0.64, y: h * 0.72))
        p.closeSubpath()
        shadowed(8, 4, 0.32) { stroke(p, ink(0xFFFFFF), w * 0.12); fill(p, tint ?? ink(0xD1382C)) }
        fill(p, tint ?? ink(0xD1382C))
        if line(0).isEmpty { fill(CGPath(ellipseIn: CGRect(x: c.x - r * 0.38, y: c.y - r * 0.38, width: r * 0.76, height: r * 0.76), transform: nil), ink(0xFFFFFF)) }
        else { type(line(0), "font-inter@800", in: CGRect(x: c.x - r * 0.6, y: c.y - r * 0.5, width: r * 1.2, height: r), ink(0xFFFFFF)) }
    }
    mutating func barcode() {
        fill(CGPath(rect: box, transform: nil), ink(0xFFFFFF))
        var x = w * 0.07
        while x < w * 0.93 { let bar = CGFloat([2, 3, 4, 6][Int(rng.next() % 4)]); ctx.setFillColor(CGColor(gray: 0.05, alpha: 1)); ctx.fill(CGRect(x: x, y: h * 0.09, width: min(bar, w * 0.93 - x), height: h * 0.64)); x += bar + CGFloat([2, 3, 5][Int(rng.next() % 3)]) }
        type(line(0), "font-jetbrainsmono@600", in: CGRect(x: w * 0.07, y: h * 0.77, width: w * 0.86, height: h * 0.15), CGColor(gray: 0.05, alpha: 1), tracking: 2)
    }

    // MARK: Bands that run across every slide

    func airmail() {
        let step = h * 1.25
        ctx.saveGState(); ctx.clip(to: box)
        for (i, x) in stride(from: -h, to: w + h, by: step * 2).enumerated() {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x, y: h)); p.addLine(to: CGPoint(x: x + h * 0.7, y: 0)); p.addLine(to: CGPoint(x: x + h * 0.7 + step, y: 0)); p.addLine(to: CGPoint(x: x + step, y: h)); p.closeSubpath()
            fill(p, i % 2 == 0 ? ink(0xC8372D) : ink(0x27477A))
        }
        ctx.restoreGState()
    }
    func sprockets() {
        ctx.setFillColor(tint ?? ink(0xF4EFE4))
        // 54 px apart, so a hole never straddles a 1080 px cut.
        for x in stride(from: CGFloat(27), to: w, by: 54) {
            ctx.addPath(CGPath(roundedRect: CGRect(x: x - 14, y: h * 0.18, width: 28, height: h * 0.64), cornerWidth: 5, cornerHeight: 5, transform: nil)); ctx.fillPath()
        }
    }
    func checker() {
        let s = h / 2, color = tint ?? ink(0x17171A)
        ctx.setFillColor(color)
        for col in 0..<Int((w / s).rounded(.up)) { for row in 0..<2 where (row + col) % 2 == 0 { ctx.fill(CGRect(x: CGFloat(col) * s, y: CGFloat(row) * s, width: s, height: s)) } }
    }
    /// A dashed route from slide to slide. `string` holds the waypoints as "x,y" fractions of the box.
    func trail() {
        let points = lines.compactMap { s -> CGPoint? in
            let v = s.split(separator: ",").compactMap { Double($0) }
            return v.count == 2 ? CGPoint(x: w * v[0], y: h * v[1]) : nil
        }
        guard points.count > 1 else { return }
        let p = Pen.smooth(points)
        ctx.saveGState(); ctx.setLineDash(phase: 0, lengths: [3, 19])
        stroke(p, tint ?? ink(0x2F4A3A), 8); ctx.restoreGState()
    }
    static func smooth(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath(); p.move(to: pts[0])
        for i in 0..<(pts.count - 1) {
            let a = pts[max(0, i - 1)], b = pts[i], c = pts[i + 1], d = pts[min(pts.count - 1, i + 2)]
            p.addCurve(to: c, control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6), control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
        }
        return p
    }
    func viewfinder() {
        let c = tint ?? ink(0xFFFFFF, 0.95), arm = min(w, h) * 0.09, p = CGMutablePath()
        for (x, y, dx, dy) in [(0, 0, 1, 1), (w, 0, -1, 1), (0, h, 1, -1), (w, h, -1, -1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            p.move(to: CGPoint(x: x + dx * arm, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + dy * arm))
        }
        ctx.saveGState(); ctx.setShadow(offset: .zero, blur: 7, color: CGColor(gray: 0, alpha: 0.45)); stroke(p, c, 4); ctx.restoreGState()
    }
    func swatches() {
        let colors = lines.compactMap { UInt32($0.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) }
        guard !colors.isEmpty else { return }
        let step = (w - h) / CGFloat(max(1, colors.count - 1))
        for (i, c) in colors.enumerated() {
            let r = CGRect(x: colors.count == 1 ? 0 : step * CGFloat(i), y: 0, width: h, height: h)
            shadowed(6, 2, 0.18) { fill(CGPath(ellipseIn: r, transform: nil), ink(0xFFFFFF)) }
            fill(CGPath(ellipseIn: r.insetBy(dx: h * 0.06, dy: h * 0.06), transform: nil), ink(c))
        }
    }

    // MARK: Marker doodles

    mutating func wobble(_ pts: [CGPoint], _ amount: CGFloat) -> [CGPoint] {
        pts.map { CGPoint(x: $0.x + CGFloat(rng.range(-1, 1)) * amount, y: $0.y + CGFloat(rng.range(-1, 1)) * amount) }
    }
    mutating func doodle(_ name: String) {
        let color = tint ?? ink(0xD1382C), m = min(w, h), t = max(4, m * 0.05), pad = t
        let c = CGPoint(x: w / 2, y: h / 2)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: pad + x * (w - 2 * pad), y: pad + y * (h - 2 * pad)) }
        switch name {
        case "heart":
            for _ in 0..<2 {
                let p = CGMutablePath(), s = wobble([at(0.5, 0.95), at(0.02, 0.3), at(0.5, 0.24), at(0.98, 0.28)], m * 0.025)
                p.move(to: s[0])
                p.addCurve(to: s[1], control1: at(0.25, 0.75), control2: at(0.02, 0.56)); p.addCurve(to: s[2], control1: at(0.03, -0.08), control2: at(0.43, -0.06))
                p.addCurve(to: s[3], control1: at(0.57, -0.06), control2: at(0.97, -0.08)); p.addCurve(to: CGPoint(x: s[0].x + t * 0.6, y: s[0].y - t * 0.4), control1: at(0.98, 0.56), control2: at(0.72, 0.76))
                stroke(p, color, t)
            }
        case "star":
            let order = [0, 2, 4, 1, 3, 0]
            let pts = wobble(order.map { i in let a = -CGFloat.pi / 2 + CGFloat(i) * 2 * .pi / 5; return CGPoint(x: c.x + cos(a) * (m / 2 - pad), y: c.y + sin(a) * (m / 2 - pad)) }, m * 0.03)
            let p = CGMutablePath(); p.addLines(between: pts); stroke(p, color, t)
        case "sparkle":
            func twinkle(_ centre: CGPoint, _ r: CGFloat) {
                let p = CGMutablePath(); p.move(to: CGPoint(x: centre.x, y: centre.y - r))
                for i in 1...4 { let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 2; p.addQuadCurve(to: CGPoint(x: centre.x + cos(a) * r, y: centre.y + sin(a) * r), control: centre) }
                fill(p, color)
            }
            twinkle(CGPoint(x: w * 0.42, y: h * 0.56), m * 0.42); twinkle(CGPoint(x: w * 0.82, y: h * 0.2), m * 0.19); twinkle(CGPoint(x: w * 0.86, y: h * 0.82), m * 0.12)
        case "arrow":
            let shaft = Pen.smooth(wobble([at(0.02, 0.2), at(0.3, 0.72), at(0.62, 0.8), at(0.95, 0.42)], m * 0.03)); stroke(shaft, color, t)
            let head = CGMutablePath(); head.addLines(between: wobble([at(0.66, 0.42), at(0.96, 0.4), at(0.98, 0.84)], m * 0.015)); stroke(head, color, t)
        case "ring":
            // A grease-pencil loop that overshoots where it closes.
            let pts = (0...26).map { i -> CGPoint in
                let a = -CGFloat.pi * 0.7 + CGFloat(i) / 26 * 2 * .pi * 1.12, grow = 1 - CGFloat(i) / 26 * 0.05
                return CGPoint(x: c.x + cos(a) * (w / 2 - pad) * grow, y: c.y + sin(a) * (h / 2 - pad) * grow)
            }
            stroke(Pen.smooth(wobble(pts, m * 0.008)), color, max(6, m * 0.02))
        case "underline":
            stroke(Pen.smooth(wobble([at(0, 0.35), at(0.35, 0.2), at(0.7, 0.3), at(1, 0.15)], h * 0.06)), color, max(5, h * 0.16))
            stroke(Pen.smooth(wobble([at(0.08, 0.85), at(0.4, 0.66), at(0.86, 0.72)], h * 0.05)), color, max(4, h * 0.13))
        case "squiggle":
            let n = max(4, Int(w / max(1, h) * 1.6)); stroke(Pen.smooth((0...n).map { at(CGFloat($0) / CGFloat(n), $0 % 2 == 0 ? 0.1 : 0.9) }), color, max(5, h * 0.14))
        default: // burst
            let p = CGMutablePath()
            for i in 0..<9 { let a = CGFloat(i) * 2 * .pi / 9 + CGFloat(rng.range(-0.08, 0.08)); p.move(to: CGPoint(x: c.x + cos(a) * m * 0.24, y: c.y + sin(a) * m * 0.24)); p.addLine(to: CGPoint(x: c.x + cos(a) * (m / 2 - pad), y: c.y + sin(a) * (m / 2 - pad))) }
            stroke(p, color, t)
        }
    }

    // MARK: Die-cut stickers

    func dieCut(_ silhouette: [CGPath]) {
        let edge = min(w, h) * 0.075
        shadowed(10, 4, 0.3) {
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            for p in silhouette { stroke(p, ink(0xFFFFFF), edge * 2); fill(p, ink(0xFFFFFF)) }
            ctx.endTransparencyLayer()
        }
    }
    func sticker(_ name: String) {
        let m = min(w, h), c = CGPoint(x: w / 2, y: h / 2), r = m * 0.4
        func circle(_ x: CGFloat, _ y: CGFloat, _ rad: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2), transform: nil) }
        func turned(_ path: CGPath, _ angle: CGFloat, _ about: CGPoint) -> CGPath {
            var t = CGAffineTransform(translationX: about.x, y: about.y).rotated(by: angle).translatedBy(x: -about.x, y: -about.y)
            return path.copy(using: &t)!
        }
        switch name {
        case "daisy":
            let petal = CGPath(ellipseIn: CGRect(x: c.x - r * 0.2, y: c.y - r, width: r * 0.4, height: r * 0.86), transform: nil)
            let petals = (0..<10).map { turned(petal, CGFloat($0) * .pi / 5, c) }
            dieCut(petals); for p in petals { fill(p, tint ?? ink(0xFFFFFF)); stroke(p, ink(0xD9CBB0), 1.5) }
            fill(circle(c.x, c.y, r * 0.32), ink(0xF2B632)); fill(circle(c.x - r * 0.06, c.y - r * 0.08, r * 0.18), ink(0xF8CF5F))
        case "sun":
            let ray = CGMutablePath(); ray.move(to: CGPoint(x: c.x - r * 0.17, y: c.y - r * 0.62)); ray.addLine(to: CGPoint(x: c.x, y: c.y - r)); ray.addLine(to: CGPoint(x: c.x + r * 0.17, y: c.y - r * 0.62)); ray.closeSubpath()
            let rays = (0..<12).map { turned(ray, CGFloat($0) * .pi / 6, c) }
            dieCut(rays + [circle(c.x, c.y, r * 0.66)]); for p in rays { fill(p, ink(0xE8743B)) }
            fill(circle(c.x, c.y, r * 0.6), tint ?? ink(0xF6B93B)); stroke(circle(c.x, c.y, r * 0.47), ink(0xE8743B, 0.6), m * 0.012)
        case "cloud":
            let puffs = [circle(w * 0.3, h * 0.58, h * 0.2), circle(w * 0.48, h * 0.42, h * 0.27), circle(w * 0.68, h * 0.55, h * 0.22),
                         CGPath(roundedRect: CGRect(x: w * 0.14, y: h * 0.54, width: w * 0.72, height: h * 0.25), cornerWidth: h * 0.12, cornerHeight: h * 0.12, transform: nil)]
            dieCut(puffs); for p in puffs { fill(p, tint ?? ink(0xBFDDEE)) }
            let shine = CGMutablePath(); shine.addArc(center: CGPoint(x: w * 0.48, y: h * 0.42), radius: h * 0.18, startAngle: .pi * 1.05, endAngle: .pi * 1.5, clockwise: false); stroke(shine, ink(0xFFFFFF, 0.9), m * 0.03)
        case "smiley":
            let face = circle(c.x, c.y, r)
            dieCut([face]); fill(face, tint ?? ink(0xF9D649))
            for x in [-0.32, 0.32] as [CGFloat] { fill(CGPath(ellipseIn: CGRect(x: c.x + x * r - r * 0.09, y: c.y - r * 0.4, width: r * 0.18, height: r * 0.36), transform: nil), ink(0x221E1A)) }
            let mouth = CGMutablePath(); mouth.addArc(center: CGPoint(x: c.x, y: c.y + r * 0.02), radius: r * 0.58, startAngle: .pi * 0.12, endAngle: .pi * 0.88, clockwise: false); stroke(mouth, ink(0x221E1A), r * 0.09)
        case "cherry":
            let a = circle(w * 0.32, h * 0.68, m * 0.17), b = circle(w * 0.66, h * 0.74, m * 0.17), stems = CGMutablePath()
            stems.move(to: CGPoint(x: w * 0.32, y: h * 0.54)); stems.addQuadCurve(to: CGPoint(x: w * 0.62, y: h * 0.16), control: CGPoint(x: w * 0.38, y: h * 0.26))
            stems.move(to: CGPoint(x: w * 0.66, y: h * 0.6)); stems.addQuadCurve(to: CGPoint(x: w * 0.62, y: h * 0.16), control: CGPoint(x: w * 0.7, y: h * 0.34))
            let leaf = CGMutablePath(); leaf.move(to: CGPoint(x: w * 0.62, y: h * 0.17)); leaf.addQuadCurve(to: CGPoint(x: w * 0.92, y: h * 0.26), control: CGPoint(x: w * 0.8, y: h * 0.06)); leaf.addQuadCurve(to: CGPoint(x: w * 0.62, y: h * 0.17), control: CGPoint(x: w * 0.76, y: h * 0.34))
            let stemShape = stems.copy(strokingWithWidth: m * 0.03, lineCap: .round, lineJoin: .round, miterLimit: 2)
            dieCut([a, b, leaf, stemShape]); fill(stemShape, ink(0x4E7A3A)); fill(leaf, ink(0x6FA04F))
            for (p, x, y) in [(a, 0.32, 0.68), (b, 0.66, 0.74)] as [(CGPath, CGFloat, CGFloat)] { fill(p, tint ?? ink(0xC9262E)); fill(circle(w * x - m * 0.06, h * y - m * 0.06, m * 0.035), ink(0xFFFFFF, 0.8)) }
        case "butterfly":
            var wings: [CGPath] = []
            for side in [-1, 1] as [CGFloat] {
                let up = CGMutablePath(); up.move(to: c); up.addCurve(to: CGPoint(x: c.x + side * r * 1.05, y: c.y - r * 0.75), control1: CGPoint(x: c.x + side * r * 0.2, y: c.y - r * 0.9), control2: CGPoint(x: c.x + side * r * 0.8, y: c.y - r * 1.15)); up.addCurve(to: c, control1: CGPoint(x: c.x + side * r * 1.2, y: c.y - r * 0.1), control2: CGPoint(x: c.x + side * r * 0.5, y: c.y + r * 0.1))
                let low = CGMutablePath(); low.move(to: c); low.addCurve(to: CGPoint(x: c.x + side * r * 0.72, y: c.y + r * 0.82), control1: CGPoint(x: c.x + side * r * 0.9, y: c.y), control2: CGPoint(x: c.x + side * r * 1.05, y: c.y + r * 0.6)); low.addCurve(to: c, control1: CGPoint(x: c.x + side * r * 0.35, y: c.y + r * 0.95), control2: CGPoint(x: c.x + side * r * 0.1, y: c.y + r * 0.4))
                wings += [up, low]
            }
            dieCut(wings); let base = tint ?? ink(0x4C8FC9)
            for p in wings { fill(p, base); stroke(p, ink(0x1D2B3A), m * 0.022) }
            for side in [-1, 1] as [CGFloat] { fill(circle(c.x + side * r * 0.72, c.y - r * 0.58, r * 0.13), ink(0xFFFFFF, 0.75)); fill(circle(c.x + side * r * 0.55, c.y + r * 0.5, r * 0.1), ink(0xFFFFFF, 0.6)) }
            fill(CGPath(ellipseIn: CGRect(x: c.x - r * 0.07, y: c.y - r * 0.5, width: r * 0.14, height: r), transform: nil), ink(0x1D2B3A))
        case "leaf":
            let p = CGMutablePath(); p.move(to: CGPoint(x: w * 0.14, y: h * 0.86)); p.addCurve(to: CGPoint(x: w * 0.88, y: h * 0.12), control1: CGPoint(x: w * 0.02, y: h * 0.3), control2: CGPoint(x: w * 0.5, y: h * 0.06)); p.addCurve(to: CGPoint(x: w * 0.14, y: h * 0.86), control1: CGPoint(x: w * 0.94, y: h * 0.56), control2: CGPoint(x: w * 0.62, y: h * 0.96))
            dieCut([p]); fill(p, tint ?? ink(0x4F8A5B))
            let veins = CGMutablePath(); veins.move(to: CGPoint(x: w * 0.14, y: h * 0.86)); veins.addQuadCurve(to: CGPoint(x: w * 0.8, y: h * 0.2), control: CGPoint(x: w * 0.42, y: h * 0.5))
            for t in [0.3, 0.5, 0.7] as [CGFloat] { let x = w * (0.14 + 0.66 * t), y = h * (0.86 - 0.66 * t); veins.move(to: CGPoint(x: x, y: y)); veins.addLine(to: CGPoint(x: x + w * 0.03, y: y - h * 0.18)); veins.move(to: CGPoint(x: x, y: y)); veins.addLine(to: CGPoint(x: x + w * 0.18, y: y - h * 0.01)) }
            stroke(veins, ink(0xFFFFFF, 0.55), m * 0.018)
        default: // bolt
            let p = CGMutablePath(); p.addLines(between: [CGPoint(x: w * 0.58, y: h * 0.1), CGPoint(x: w * 0.24, y: h * 0.56), CGPoint(x: w * 0.47, y: h * 0.56), CGPoint(x: w * 0.4, y: h * 0.9), CGPoint(x: w * 0.76, y: h * 0.42), CGPoint(x: w * 0.53, y: h * 0.42)]); p.closeSubpath()
            dieCut([p]); fill(p, tint ?? ink(0xF6C82D))
        }
    }
}

/// Measured, optically centred type for styles.
enum StyleType {
    private static func attributed(_ string: String, fontID: String, size: CGFloat, tracking: CGFloat, color: CGColor?) -> CTLine {
        var attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): BundledFonts.font(id: fontID, size: Double(size))]
        if let color { attrs[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = color }
        if tracking != 0 { attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = tracking }
        return CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attrs))
    }
    static func width(_ string: String, fontID: String, size: CGFloat, tracking: CGFloat) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(attributed(string, fontID: fontID, size: size, tracking: tracking, color: nil), nil, nil, nil)) - (string.isEmpty ? 0 : tracking)
    }
    static func fittingSize(_ string: String, fontID: String, size: CGFloat, tracking: CGFloat, width: CGFloat) -> CGFloat {
        let measured = self.width(string, fontID: fontID, size: size, tracking: tracking)
        return measured > width ? size * width / measured : size
    }

    /// Draws one line inside `r`, shrunk until it fits the width. `align` runs 0 (left) … 1 (right).
    static func draw(_ string: String, fontID: String, size: CGFloat, tracking: CGFloat = 0, color: CGColor, in r: CGRect, align: CGFloat,
                     flipped: Bool, baselineCap: Bool = false, stroke: (CGColor, CGFloat)? = nil, ctx: CGContext) {
        let fitted = fittingSize(string, fontID: fontID, size: size, tracking: tracking, width: r.width)
        let track = tracking * fitted / max(size, 1)
        let font = BundledFonts.font(id: fontID, size: Double(fitted))
        let line = attributed(string, fontID: fontID, size: fitted, tracking: track, color: color)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) - track
        // Centred on the cap height, which is what the eye reads as the middle of a line.
        let cap = CTFontGetCapHeight(font)
        ctx.saveGState()
        ctx.textMatrix = .identity
        let x = r.minX + (r.width - width) * align
        ctx.translateBy(x: x, y: r.midY + (flipped ? cap / 2 : -cap / 2))
        if flipped { ctx.scaleBy(x: 1, y: -1) }
        ctx.textPosition = .zero
        if let stroke {
            // Variable fonts build letters from overlapping strokes; merged, only the outer edge is drawn.
            let outline = path(line).normalized(using: .winding)
            ctx.addPath(outline); ctx.setStrokeColor(stroke.0); ctx.setLineWidth(stroke.1 * fitted / max(size, 1)); ctx.setLineJoin(.round); ctx.strokePath()
        } else { CTLineDraw(line, ctx) }
        ctx.restoreGState()
    }

    /// One glyph scaled to fill `r`, whatever its font's metrics (flipped space).
    static func drawGlyph(_ string: String, fontID: String, color: CGColor, in r: CGRect, ctx: CGContext) {
        let outline = path(attributed(string, fontID: fontID, size: 200, tracking: 0, color: color))
        let b = outline.boundingBoxOfPath
        guard b.width > 0, b.height > 0 else { return }
        let scale = min(r.width / b.width, r.height / b.height)
        ctx.saveGState()
        ctx.translateBy(x: r.midX, y: r.midY); ctx.scaleBy(x: scale, y: -scale); ctx.translateBy(x: -b.midX, y: -b.midY)
        ctx.addPath(outline); ctx.setFillColor(color); ctx.fillPath()
        ctx.restoreGState()
    }

    private static func path(_ line: CTLine) -> CGPath {
        let out = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count), positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs); CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let font = attributes[kCTFontAttributeName as String] as! CTFont
            for i in 0..<count {
                if let g = CTFontCreatePathForGlyph(font, glyphs[i], nil) { out.addPath(g, transform: CGAffineTransform(translationX: positions[i].x, y: positions[i].y)) }
            }
        }
        return out
    }
}
