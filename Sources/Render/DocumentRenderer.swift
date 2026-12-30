import Core
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO

/// Rasterizes document layers directly, slicing the document-space canvas for each output slide.
public struct DocumentRenderer: Sendable {
    public init() {}

    public func render(_ document: CanvasDocument, photos: [AssetID: PhotoRecord], sourceFolder: URL,
                       outputDirectory: URL, recipe: Recipe? = nil, recipeText: String? = nil) throws -> CarouselRenderer.Outcome {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        var result = CarouselRenderer.Outcome()
        for slide in 0..<document.slideCount {
            let name = String(format: "slide-%02d.png", slide + 1)
            do {
                let image = try renderSlide(document, slide: slide, photos: photos, sourceFolder: sourceFolder,
                                            recipe: recipe, recipeText: recipeText)
                try CarouselRenderer.writePNG(image, to: outputDirectory.appending(path: name))
                result.names.append(name)
            } catch { result.failures.append("slide \(slide + 1): \(error)") }
        }
        return result
    }

    /// Renders one document revision using exactly the same painter and treatment path as export.
    /// iOS previews can call this without maintaining a separate approximation of the document renderer.
    public func renderSlide(_ document: CanvasDocument, slide: Int, photos: [AssetID: PhotoRecord], sourceFolder: URL) throws -> CGImage {
        try renderSlide(document, slide: slide, photos: photos, sourceFolder: sourceFolder, recipe: nil, recipeText: nil)
    }

    /// Drafts are browsed, not exported, so they are written small and fast.
    public static func writeJPEG(_ image: CGImage, to url: URL, quality: Double = 0.86) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else { throw RenderError.encodeFailed(url.lastPathComponent) }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw RenderError.encodeFailed(url.lastPathComponent) }
    }

    /// The same slide at a fraction of the export size, for a browser that shows many styles at once.
    /// `source` can hand back a small decoded copy instead of the original.
    public func previewSlide(_ document: CanvasDocument, slide: Int, scale: Double, photos: [AssetID: PhotoRecord],
                             source: @escaping (PhotoRecord) -> URL) throws -> CGImage {
        try draw(document, slide: slide, photos: photos, scale: scale, source: source)
    }

    private func renderSlide(_ document: CanvasDocument, slide: Int, photos: [AssetID: PhotoRecord], sourceFolder: URL,
                             recipe: Recipe?, recipeText: String?) throws -> CGImage {
        guard (0..<document.slideCount).contains(slide) else { throw RenderError.encodeFailed("slide index \(slide) is outside the document") }
        if isLegacyConversion(document), let carousel = legacyCarousel(document) {
            let seed = UInt64(document.seed, radix: 16) ?? 0
            return try CarouselRenderer().renderSlide(carousel.slides[slide], aspect: document.aspect, photos: photos,
                sourceFolder: sourceFolder, seed: seed &+ UInt64(slide) &* 0x9E37, recipe: recipe,
                recipeText: recipeText, slideCount: document.slideCount)
        }
        return try draw(document, slide: slide, photos: photos, scale: 1) { sourceFolder.appending(path: $0.sourceRelativePaths[0]) }
    }

    private func legacyCarousel(_ document: CanvasDocument) -> ResolvedCarousel? {
        let slides = (0..<document.slideCount).map { index -> ResolvedSlide in
            let elements = document.layers(onSlide: index).map { layer in
                ResolvedElement(kind: layer.kind == .photo ? .photo : layer.kind == .text ? .stamp : .tape,
                                assetID: layer.assetID, text: layer.string,
                                frame: UnitRect(x: layer.frame.x * Double(document.slideCount) - Double(index), y: layer.frame.y,
                                                width: layer.frame.width * Double(document.slideCount), height: layer.frame.height),
                                rotationDegrees: layer.rotation, crop: layer.crop, zIndex: layer.z, opacity: layer.opacity,
                                border: layer.border, shadow: layer.shadow, adjustments: layer.adjustments,
                                fontID: layer.fontID, fontSize: layer.size, textColor: layer.colour,
                                alignment: layer.alignment, lineSpacing: layer.lineHeight, letterSpacing: layer.tracking,
                                numberOfLines: layer.lineCount, textRole: layer.textRole)
            }
            return ResolvedSlide(index: index, primitive: .fullBleed, requestedPrimitive: .fullBleed,
                                 background: document.slideBackgrounds[safe: index] ?? "plain",
                                 grain: document.slideGrain[safe: index] ?? 0, filmEdge: document.slideFilmEdges[safe: index] ?? false,
                                 elements: elements, warnings: [], variant: document.slideVariants?[safe: index] ?? nil)
        }
        return ResolvedCarousel(id: document.id, aspect: document.aspect, seed: document.seed,
                                resolverVersion: ResolvedCarousel.resolverVersion, slides: slides)
    }

    private func isLegacyConversion(_ d: CanvasDocument) -> Bool {
        guard !d.layers.isEmpty, !d.seamless, d.recipeID == nil, d.templateID == nil,
              !(d.slideVariants?.contains(where: { $0?.hasPrefix("template.") == true }) ?? false),
              d.sourcePlanID == d.id, d.slideBackgrounds.count == d.slideCount else { return false }
        // `ResolvedElement` (the legacy bridge target) has no `mask` field, so a photo layer carrying a real
        // mask (rounded/torn) must never be misrouted through legacyRender, which would silently drop it.
        return d.layers.allSatisfy { l in
            (l.mask == nil || l.mask == .rect) &&
            (l.kind == .photo || (l.kind == .text && l.fontID == "DSEG7Classic-Bold") ||
             (l.kind == .sticker && l.assetID == nil && l.string == nil))
        }
    }

    private func draw(_ d: CanvasDocument, slide: Int, photos: [AssetID: PhotoRecord], scale: Double,
                      source: (PhotoRecord) -> URL) throws -> CGImage {
        let w=d.aspect.exportWidth, h=d.aspect.exportHeight
        let pixelW = max(1, Int((Double(w) * scale).rounded())), pixelH = max(1, Int((Double(h) * scale).rounded()))
        let ctx=CGContext(data:nil,width:pixelW,height:pixelH,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.interpolationQuality = .high
        if scale != 1 { ctx.scaleBy(x: CGFloat(pixelW) / CGFloat(w), y: CGFloat(pixelH) / CGFloat(h)) }
        let canvas=CGRect(x:0,y:0,width:w,height:h)
        let renderSeed = (UInt64(d.seed, radix: 16) ?? seedValue(d.seed)) &+ UInt64(slide) &* 0x9E37
        var rng = SeededRandom(seed: renderSeed)
        drawBackground(d, slide: slide, in: ctx, canvas: canvas, photos: photos, source: source, rng: &rng)
        let sliceX=Double(slide)*Double(w)
        ctx.saveGState(); ctx.translateBy(x: -CGFloat(sliceX), y: 0)
        let docW=Double(w)*Double(d.slideCount)
        for l in d.layers(onSlide: slide).sorted(by:{$0.z<$1.z}) {
            let rect=CGRect(x:CGFloat(l.frame.x*docW),y:CGFloat(Double(h)-(l.frame.y+l.frame.height)*Double(h)),width:CGFloat(l.frame.width*docW),height:CGFloat(l.frame.height*Double(h)))
            ctx.saveGState(); ctx.translateBy(x:rect.midX,y:rect.midY); ctx.rotate(by: -l.rotation * .pi / 180)
            let r=CGRect(x:-rect.width/2,y:-rect.height/2,width:rect.width,height:rect.height)
            ctx.setAlpha(l.opacity)
            switch l.kind {
            case .frame:
                guard let photoID = l.assetID, let record = photos[photoID],
                      let frameID = l.frameAssetID, let frame = FrameAssetRegistry.asset(imageAssetID: frameID),
                      let frameImage = FrameAssetRegistry.image(imageAssetID: frameID) else { continue }
                let window = frame.photoWindow
                let photoRect = CGRect(x: r.minX + CGFloat(window.x) * r.width,
                                       y: r.minY + CGFloat(1 - window.y - window.height) * r.height,
                                       width: CGFloat(window.width) * r.width, height: CGFloat(window.height) * r.height)
                let photo = try CarouselRenderer.decodeCropped(source(record), record: record,
                    crop: l.crop ?? UnitRect(x: 0, y: 0, width: 1, height: 1), frame: photoRect.size.scaled(scale))
                ctx.saveGState(); ctx.clip(to: photoRect); ctx.draw(photo, in: photoRect); ctx.restoreGState()
                ctx.draw(frameImage, in: r)
            case .photo:
                guard let id=l.assetID,let record=photos[id] else { continue }
                let crop = l.crop ?? UnitRect(x:0,y:0,width:1,height:1)
                var img=try CarouselRenderer.decodeCropped(source(record),record:record,crop:crop,frame:r.size.scaled(scale))
                img=adjust(img,l.adjustments)
                let short = CGFloat(min(w, h))
                func castShadow() {
                    // Shadows ignore the transform, so they are scaled by hand.
                    ctx.setShadow(offset:CGSize(width:0,height:-0.006*short*scale),blur:0.022*short*scale,color:CGColor(gray:0,alpha:0.28))
                }
                if l.mask == .cutout {
                    let edge = CGFloat(l.border) * short * CGFloat(img.width) / max(1, r.width)
                    guard let subject = SubjectCutout.lift(img, edge: edge, key: "\(id.rawValue)-\(crop.x)-\(crop.y)-\(crop.width)-\(crop.height)-\(l.adjustments.map { "\($0)" } ?? "")") else {
                        ctx.restoreGState(); continue
                    }
                    if l.shadow { castShadow() }
                    ctx.draw(subject, in: r)
                    ctx.restoreGState(); continue
                }
                if l.shadow { castShadow() }
                if let mount = l.mount {
                    drawMount(mount, layer: l, picture: r, in: ctx)
                } else if l.border>0 { let b=CGFloat(l.border*Double(min(w,h)));ctx.setFillColor(color(l.mountColour) ?? CGColor(gray:1,alpha:1));ctx.fill(r.insetBy(dx:-b,dy:-b)) }
                // With paper under it the paper casts the shadow; a bare photo casts its own.
                if l.mount != nil || l.border > 0 { ctx.setShadow(offset:.zero,blur:0,color:nil) }
                if let radius = l.cornerRadius, radius > 0 {
                    ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(r.width, r.height) * CGFloat(radius),
                                       cornerHeight: min(r.width, r.height) * CGFloat(radius), transform: nil))
                    ctx.clip()
                } else if let mask=l.mask { ctx.addPath(maskPath(mask,r:r,seed:seedValue(d.seed)));ctx.clip() }
                ctx.draw(img,in:r)
            case .text:
                if l.shapeKind == "legacy-stamp" {
                    try StampRenderer.draw(ctx, text: l.string ?? "", rect: r, opacity: 1)
                } else if l.shapeKind == "line" {
                    drawLine(ctx, l, r: r, scale: scale)
                } else {
                    drawText(ctx,l,r:r)
                }
            case .sticker, .texture:
                if l.kind == .sticker, l.shapeKind == "legacy-tape" {
                    // The layer's CGContext is already centered, rotated and alpha-adjusted above.
                    StyleLayer.tape(ctx, rect: r, rotationDegrees: 0, opacity: 1, rng: &rng)
                } else if let id=l.assetID?.rawValue, StyleArt.handles(id) {
                    if let blend = l.textureBlend { ctx.setBlendMode(self.blend(blend)) }
                    StyleArt.draw(id, in: ctx, rect: r, text: l.string, tint: color(l.stickerTint), fontID: l.fontID, seed: seedValue(d.seed) &+ seedValue(l.id))
                } else if let id=l.assetID?.rawValue,let asset=KitAssetRegistry.asset(id:id) {
                    ctx.setBlendMode(l.kind == .texture ? blend(l.textureBlend) : .normal)
                    asset.draw(in:ctx,rect:r,seed:seedValue(d.seed),tint:l.stickerTint.flatMap(color))
                }
            case .shape:
                let p=CGMutablePath(); let k=l.shapeKind ?? "rect"
                if k == "line" { p.move(to:CGPoint(x:r.minX,y:r.midY));p.addLine(to:CGPoint(x:r.maxX,y:r.midY)) }
                else if k == "roundedRect" { p.addRoundedRect(in:r,cornerWidth:min(r.width,r.height)*0.14,cornerHeight:min(r.width,r.height)*0.14) }
                else { p.addRect(r) }
                if let c=color(l.fill) { ctx.addPath(p);ctx.setFillColor(c);ctx.fillPath() }
                if let c=color(l.stroke) { ctx.addPath(p);ctx.setStrokeColor(c);ctx.setLineWidth(max(1,CGFloat(l.border)));ctx.strokePath() }
            }
            ctx.restoreGState()
        }
        ctx.restoreGState()
        if d.slideFilmEdges[safe: slide] == true { StyleLayer.filmEdge(ctx, size: canvas.size) }
        if let strength = d.slideGrain[safe: slide], strength > 0 { StyleLayer.grain(ctx, size: canvas.size, strength: strength, rng: &rng) }
        return ctx.makeImage()!
    }

    private func drawBackground(_ d: CanvasDocument, slide: Int, in c: CGContext, canvas: CGRect,
                                photos: [AssetID:PhotoRecord], source: (PhotoRecord) -> URL, rng: inout SeededRandom) {
        guard slide < d.slideBackgrounds.count else {
            drawFill(d.background, in: c, canvas: canvas, photos: photos, source: source)
            if case .paper = d.background { StyleLayer.paper(c, size: canvas.size, rng: &rng) }
            return
        }
        let raw = d.slideBackgrounds[slide]
        if raw.hasPrefix("ground:") {
            StyleGround.draw(raw, slide: slide, canvas: canvas, rng: &rng, ctx: c)
        } else if raw == "paper" {
            c.setFillColor(CarouselRenderer.paperColor); c.fill(canvas); StyleLayer.paper(c, size: canvas.size, rng: &rng)
        } else if raw == "white" {
            c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); c.fill(canvas)
        } else if raw.hasPrefix("wash:"), let asset = raw.split(separator: ":").dropFirst().first.map(String.init),
                  let record = photos[AssetID(rawValue: asset)] {
            if let base = try? CarouselRenderer.decodeCropped(source(record), record: record,
                    crop: UnitRect(x: 0, y: 0, width: 1, height: 1),
                    frame: CGSize(width: canvas.width * 0.34, height: canvas.height * 0.34)),
               let wash = CarouselRenderer.photoWash(base, size: canvas.size) {
                c.draw(wash, in: canvas); c.setFillColor(CGColor(gray: 0, alpha: 0.24)); c.fill(canvas)
            } else { drawFill(d.background, in: c, canvas: canvas, photos: photos, source: source) }
        } else if raw.hasPrefix("tone:") {
            c.setFillColor(GroundTone.color(raw, photos: photos, source: source) ?? CarouselRenderer.paperColor)
            c.fill(canvas)
        } else if raw.hasPrefix("#") || (raw.count == 6 && UInt32(raw, radix: 16) != nil) {
            drawFill(.colour(raw.hasPrefix("#") ? raw : "#\(raw)"), in: c, canvas: canvas, photos: photos, source: source)
        } else {
            drawFill(d.background, in: c, canvas: canvas, photos: photos, source: source)
        }
    }

    /// A per-slide hex or paper ground wins. `plain` keeps the document fill, which is how older layouts read.
    private func drawFill(_ fill: Fill, in c: CGContext, canvas: CGRect, photos:[AssetID:PhotoRecord], source: (PhotoRecord) -> URL) {
        switch fill {
        case .colour(let s): c.setFillColor(color(s) ?? CGColor(gray:1,alpha:1));c.fill(canvas)
        case .gradient(let values):
            let cs=values.compactMap(color); if cs.count>1,let g=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:cs as CFArray,locations:nil) { c.drawLinearGradient(g,start:CGPoint(x:0,y:canvas.maxY),end:CGPoint(x:canvas.maxX,y:canvas.minY),options:[]) }
            else { c.setFillColor(cs.first ?? CGColor(gray:1,alpha:1));c.fill(canvas) }
        case .paper(let id):
            c.setFillColor(CGColor(srgbRed:0.95,green:0.93,blue:0.88,alpha:1));c.fill(canvas)
            if let id=id,let a=KitAssetRegistry.asset(id:id.rawValue) { a.draw(in:c,rect:canvas,seed:0) }
        case .photo(let id,let blur,let dim):
            if let record=photos[id],let img=try? CarouselRenderer.decodeCropped(source(record),record:record,crop:UnitRect(x:0,y:0,width:1,height:1),frame:canvas.size) {
                var out=img
                if blur>0 { let ci=CIImage(cgImage:img).clampedToExtent().applyingFilter("CIGaussianBlur",parameters:["inputRadius":blur]).cropped(to:CIImage(cgImage:img).extent); if let x=CIContext(options:[.useSoftwareRenderer:true]).createCGImage(ci,from:ci.extent){out=x} }
                c.draw(out,in:canvas);c.setFillColor(CGColor(gray:0,alpha:dim));c.fill(canvas)
            } else { c.setFillColor(CGColor(gray:1,alpha:1));c.fill(canvas) }
        }
    }
    /// The paper around a print. The picture itself is drawn on top afterwards.
    private func drawMount(_ mount: PhotoMount, layer l: DocumentLayer, picture r: CGRect, in c: CGContext) {
        let m = mount.margins, side = CGFloat(m.side) * r.width, top = CGFloat(m.top) * r.width, bottom = CGFloat(m.bottom) * r.width
        let paper = CGRect(x: r.minX - side, y: r.minY - bottom, width: r.width + side * 2, height: r.height + top + bottom)
        c.setFillColor(color(l.mountColour) ?? CGColor(srgbRed: 0.992, green: 0.988, blue: 0.975, alpha: 1))
        if mount == .stamp { c.addPath(StyleArt.perforated(paper, hole: r.width * 0.017)); c.fillPath() } else { c.fill(paper) }
        guard mount == .polaroid, let caption = l.string, !caption.isEmpty else { return }
        c.saveGState(); c.setShadow(offset: .zero, blur: 0, color: nil)
        StyleType.draw(caption, fontID: l.fontID ?? "font-gochihand", size: CGFloat(l.size ?? Double(bottom) * 0.42),
                       color: color(l.colour) ?? CGColor(gray: 0.16, alpha: 1),
                       in: CGRect(x: r.minX, y: paper.minY, width: r.width, height: bottom), align: 0.5, flipped: false, ctx: c)
        c.restoreGState()
    }

    /// One line of type, sized to its box and centred on its cap height, with an optional pill, outline and shadow.
    private func drawLine(_ c: CGContext, _ l: DocumentLayer, r: CGRect, scale: Double) {
        guard let string = l.string, !string.isEmpty else { return }
        var textRect = r
        if let pill = color(l.fill) {
            c.saveGState()
            if l.shadow { c.setShadow(offset: CGSize(width: 0, height: -4 * scale), blur: 12 * scale, color: CGColor(gray: 0, alpha: 0.24)) }
            let radius = r.height * CGFloat(l.cornerRadius ?? 0)
            c.addPath(CGPath(roundedRect: r, cornerWidth: min(radius, r.width / 2), cornerHeight: min(radius, r.height / 2), transform: nil))
            c.setFillColor(pill); c.fillPath(); c.restoreGState()
            textRect = r.insetBy(dx: r.height * 0.36, dy: 0)
        }
        c.saveGState()
        if l.shadow, l.fill == nil { c.setShadow(offset: CGSize(width: 0, height: -3 * scale), blur: 16 * scale, color: CGColor(gray: 0, alpha: 0.4)) }
        let align: CGFloat = l.alignment == "right" ? 1 : l.alignment == "left" ? 0 : 0.5
        StyleType.draw(string, fontID: l.fontID ?? "font-inter", size: CGFloat(l.size ?? Double(r.height) * 0.8), tracking: CGFloat(l.tracking ?? 0),
                       color: color(l.colour) ?? CGColor(gray: 0, alpha: 1), in: textRect, align: align, flipped: false,
                       stroke: color(l.stroke).map { ($0, CGFloat(max(1, l.border))) }, ctx: c)
        c.restoreGState()
    }

    private func drawText(_ c:CGContext,_ l:DocumentLayer,r:CGRect) {
        if let bg=color(l.fill) { c.setFillColor(bg);c.fill(CGRect(x:r.minX,y:r.minY,width:r.width,height:r.height)) }
        guard l.string != nil else { return }
        let frame = textFrame(l, rect: r)
        c.textMatrix = .identity
        CTFrameDraw(frame, c)
    }

    /// Use the actual bundled font metrics and full string, not average character width.
    /// Both preview and export use this frame; authored sizes are retained whenever they fit.
    func textFrame(_ layer: DocumentLayer, rect: CGRect) -> CTFrame {
        let string = layer.string ?? ""
        let length = (string as NSString).length
        let requested = max(1, layer.size ?? Double(rect.height * 0.7))
        func makeFrame(_ scale: Double) -> CTFrame {
            let size = requested * scale
            var attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): BundledFonts.font(id: layer.fontID ?? "font-inter", size: size),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(layer.colour) ?? CGColor(gray: 0, alpha: 1)
            ]
            if let tracking = layer.tracking { attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = tracking * scale }
            if let spacing = layer.lineHeight {
                attrs[NSAttributedString.Key(kCTParagraphStyleAttributeName as String)] = paragraph(layer.alignment ?? "left", max(1, size + spacing * scale))
            }
            let attributed = NSAttributedString(string: string, attributes: attrs)
            return CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(attributed),
                CFRange(location: 0, length: length), CGPath(rect: rect, transform: nil), nil)
        }
        func fits(_ frame: CTFrame) -> Bool {
            CTFrameGetVisibleStringRange(frame).length == length
                && (layer.lineCount.map { CFArrayGetCount(CTFrameGetLines(frame)) <= max(1, $0) } ?? true)
        }
        let original = makeFrame(1)
        guard !fits(original) else { return original }
        var low = min(1, 1 / requested), high = 1.0
        var best = makeFrame(low)
        for _ in 0..<16 {
            let mid = (low + high) / 2
            let frame = makeFrame(mid)
            if fits(frame) { low = mid; best = frame } else { high = mid }
        }
        return best
    }
    private func paragraph(_ align: String, _ height: Double) -> CTParagraphStyle {
        var alignment: CTTextAlignment = align == "center" ? .center : align == "right" ? .right : .left
        var lineHeight = CGFloat(height)
        return withUnsafePointer(to: &alignment) { alignmentPointer in
            withUnsafePointer(to: &lineHeight) { heightPointer in
                var settings = [
                    CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size,
                                            value: alignmentPointer),
                    CTParagraphStyleSetting(spec: .minimumLineHeight, valueSize: MemoryLayout<CGFloat>.size,
                                            value: heightPointer),
                    CTParagraphStyleSetting(spec: .maximumLineHeight, valueSize: MemoryLayout<CGFloat>.size,
                                            value: heightPointer),
                ]
                return CTParagraphStyleCreate(&settings, settings.count)
            }
        }
    }
    private func adjust(_ image: CGImage, _ a: PhotoAdjustments?) -> CGImage {
        PhotoAdjustmentFilter.apply(to: image, adjustments: a)
    }
    private func maskPath(_ m:Mask,r:CGRect,seed:UInt64)->CGPath {
        if m == .circle { return CGPath(ellipseIn: r, transform: nil) }
        if m == .arch {
            let p = CGMutablePath(), radius = min(r.width / 2, r.height)
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - radius))
            p.addArc(center: CGPoint(x: r.midX, y: r.maxY - radius), radius: radius, startAngle: 0, endAngle: .pi, clockwise: false)
            p.closeSubpath(); return p
        }
        if m == .rounded { return CGPath(roundedRect:r,cornerWidth:min(r.width,r.height)*0.12,cornerHeight:min(r.width,r.height)*0.12,transform:nil) };if m == .torn { let p=CGMutablePath();p.move(to:CGPoint(x:r.minX,y:r.minY));for i in 0...24 {p.addLine(to:CGPoint(x:r.minX+r.width*CGFloat(i)/24,y:r.minY+((i+Int(seed%3))%2 == 0 ? 0:r.height*0.035)))};p.addLine(to:CGPoint(x:r.maxX,y:r.maxY));p.addLine(to:CGPoint(x:r.minX,y:r.maxY));p.closeSubpath();return p };return CGPath(rect:r,transform:nil) }
    private func blend(_ s:String?)->CGBlendMode { switch s {case "multiply":.multiply;case "screen":.screen;case "overlay":.overlay;case "softLight":.softLight;default:.normal} }
    private func color(_ s:String?)->CGColor? { guard let s=s else{return nil};let v=s.trimmingCharacters(in:CharacterSet(charactersIn:"#"));guard v.count==6,let n=UInt32(v,radix:16) else{return nil};return CGColor(srgbRed:Double((n>>16)&255)/255,green:Double((n>>8)&255)/255,blue:Double(n&255)/255,alpha:1) }
    private func seedValue(_ s:String)->UInt64 { s.utf8.reduce(0){($0 &* 31) &+ UInt64($1)} }
}
private extension Collection { subscript(safe i:Index)->Element? { indices.contains(i) ? self[i] : nil } }
private extension CGSize {
    func scaled(_ factor: Double) -> CGSize { CGSize(width: width * factor, height: height * factor) }
}
