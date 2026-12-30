import Foundation

public enum Fill: Codable, Sendable, Equatable {
    case colour(String), gradient([String]), photo(AssetID, blur: Double, dim: Double), paper(AssetID?)
    private enum Keys: String, CodingKey { case type, colour, colours, assetID, blur, dim }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "colour": self = .colour(try c.decode(String.self, forKey: .colour))
        case "gradient": self = .gradient(try c.decode([String].self, forKey: .colours))
        case "photo": self = .photo(try c.decode(AssetID.self, forKey: .assetID), blur: try c.decode(Double.self, forKey: .blur), dim: try c.decode(Double.self, forKey: .dim))
        default: self = .paper(try c.decodeIfPresent(AssetID.self, forKey: .assetID))
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .colour(let v): try c.encode("colour", forKey: .type); try c.encode(v, forKey: .colour)
        case .gradient(let v): try c.encode("gradient", forKey: .type); try c.encode(v, forKey: .colours)
        case .photo(let id, let blur, let dim): try c.encode("photo", forKey: .type); try c.encode(id, forKey: .assetID); try c.encode(blur, forKey: .blur); try c.encode(dim, forKey: .dim)
        case .paper(let id): try c.encode("paper", forKey: .type); try c.encodeIfPresent(id, forKey: .assetID)
        }
    }
}

/// `cutout` keeps only the subject Vision lifts out of the crop; `border` then draws a white die-cut edge around it.
public enum Mask: String, Codable, Sendable { case rect, rounded, torn, arch, circle, cutout }
/// The paper a photo is printed on. The frame stays the picture itself; the mount is drawn outside it.
public enum PhotoMount: String, Codable, Sendable {
    case polaroid, print, stamp
    /// Extra paper around the picture (left/right, top, bottom) as a fraction of the picture's width.
    public var margins: (side: Double, top: Double, bottom: Double) {
        switch self {
        case .polaroid: (0.06, 0.06, 0.21)
        case .print: (0.035, 0.035, 0.035)
        case .stamp: (0.06, 0.06, 0.06)
        }
    }
}
public struct DocumentSlice: Codable, Sendable, Equatable { public var x, y, width, height: Double }
public struct PhotoAdjustments: Codable, Sendable, Equatable {
    public var exposure: Double = 0, contrast: Double = 0, warmth: Double = 0, saturation: Double = 0
    public var grain: Double = 0, filmLook: Double = 0
    /// Degrees the picture is turned clockwise to level it; the renderer zooms just enough to hide the corners.
    public var straighten: Double = 0
    public init(exposure: Double = 0, contrast: Double = 0, warmth: Double = 0, saturation: Double = 0, grain: Double = 0, filmLook: Double = 0,
                straighten: Double = 0) {
        self.exposure = exposure; self.contrast = contrast; self.warmth = warmth; self.saturation = saturation; self.grain = grain; self.filmLook = filmLook
        self.straighten = straighten
    }
    /// Every field is optional on disk, so documents saved before a field existed still open.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value(_ key: CodingKeys) throws -> Double { try c.decodeIfPresent(Double.self, forKey: key) ?? 0 }
        exposure = try value(.exposure); contrast = try value(.contrast); warmth = try value(.warmth)
        saturation = try value(.saturation); grain = try value(.grain); filmLook = try value(.filmLook)
        straighten = try value(.straighten)
    }
    public var isNeutral: Bool { self == PhotoAdjustments() }
}
public struct DocumentLayer: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case photo, text, sticker, shape, texture, frame }
    public var id: String, kind: Kind
    public var frame: UnitRect
    public var rotation: Double, z: Int, opacity: Double, locked: Bool, slideHint: Int?
    public var assetID: AssetID?, crop: UnitRect?, adjustments: PhotoAdjustments?, border: Double, shadow: Bool, mask: Mask?
    public var cornerRadius: Double?
    public var string: String?, fontID: String?, size: Double?, colour: String?, alignment: String?, tracking: Double?, lineHeight: Double?
    public var textRole: String?, lineCount: Int?
    public var stickerTint: String?, shapeKind: String?, fill: String?, stroke: String?, textureBlend: String?, intensity: Double?
    public var frameAssetID: String?
    /// Photo paper. On a polaroid, `string` is the caption written under the picture.
    public var mount: PhotoMount?, mountColour: String?
    public init(id: String, kind: Kind, frame: UnitRect, rotation: Double = 0, z: Int = 0, opacity: Double = 1, locked: Bool = false, slideHint: Int? = nil,
                assetID: AssetID? = nil, crop: UnitRect? = nil, adjustments: PhotoAdjustments? = nil, border: Double = 0, shadow: Bool = false, mask: Mask? = nil,
                cornerRadius: Double? = nil,
                string: String? = nil, fontID: String? = nil, size: Double? = nil, colour: String? = nil, alignment: String? = nil, tracking: Double? = nil, lineHeight: Double? = nil,
                stickerTint: String? = nil, shapeKind: String? = nil, fill: String? = nil, stroke: String? = nil, textureBlend: String? = nil, intensity: Double? = nil, frameAssetID: String? = nil,
                textRole: String? = nil, lineCount: Int? = nil, mount: PhotoMount? = nil, mountColour: String? = nil) {
        self.id=id; self.kind=kind; self.frame=frame; self.rotation=rotation; self.z=z; self.opacity=opacity; self.locked=locked; self.slideHint=slideHint
        self.assetID=assetID; self.crop=crop; self.adjustments=adjustments; self.border=border; self.shadow=shadow; self.mask=mask
        self.cornerRadius = cornerRadius
        self.string=string; self.fontID=fontID; self.size=size; self.colour=colour; self.alignment=alignment; self.tracking=tracking; self.lineHeight=lineHeight
        self.stickerTint=stickerTint; self.shapeKind=shapeKind; self.fill=fill; self.stroke=stroke; self.textureBlend=textureBlend; self.intensity=intensity
        self.frameAssetID=frameAssetID
        self.textRole=textRole; self.lineCount=lineCount
        self.mount=mount; self.mountColour=mountColour
    }
}
public struct CanvasDocument: Codable, Sendable, Equatable {
    public var id: String, aspect: CarouselAspect, slideCount: Int, seamless: Bool, background: Fill, layers: [DocumentLayer]
    public var recipeID: String?, templateID: String?, stylePackPin: String?, sourcePlanID: String?, version: String
    public var slideBackgrounds: [String], slideGrain: [Double], slideFilmEdges: [Bool], seed: String
    /// Per-slide resolver provenance. Optional so documents saved before this field was introduced still decode.
    public var slideVariants: [String?]?
    public init(id: String, aspect: CarouselAspect, slideCount: Int, seamless: Bool = false, background: Fill = .colour("#F4F1EA"), layers: [DocumentLayer] = [], recipeID: String? = nil, templateID: String? = nil, stylePackPin: String? = nil, sourcePlanID: String? = nil, version: String = "document-1", slideBackgrounds: [String] = [], slideGrain: [Double] = [], slideFilmEdges: [Bool] = [], seed: String = "0", slideVariants: [String?]? = nil) {
        self.id=id; self.aspect=aspect; self.slideCount=slideCount; self.seamless=seamless; self.background=background; self.layers=layers; self.recipeID=recipeID; self.templateID=templateID; self.stylePackPin=stylePackPin; self.sourcePlanID=sourcePlanID; self.version=version
        self.slideBackgrounds=slideBackgrounds; self.slideGrain=slideGrain; self.slideFilmEdges=slideFilmEdges; self.seed=seed; self.slideVariants=slideVariants
    }
    public func layers(onSlide index: Int) -> [DocumentLayer] {
        let selected = seamless
            ? layers.filter { let reach = horizontalReach($0); return reach.lowerBound < Double(index + 1) / Double(slideCount) && reach.upperBound > Double(index) / Double(slideCount) }
            : layers.filter { $0.slideHint == index }
        return selected.sorted { $0.z < $1.z }
    }
    /// One strip where every object is a single layer, however many slides it crosses. Older seamless documents
    /// split a photo into one fragment per slide, and those fragments must stay put.
    public var isSingleStrip: Bool { templateID?.hasPrefix("style.") == true }
    /// The document-space span a layer paints, counting its rotation, its paper and its shadow. The bare frame
    /// is not enough: a tilted print whose frame stops short of a cut still puts a corner on the next slide.
    public func horizontalReach(_ layer: DocumentLayer) -> ClosedRange<Double> {
        let docWidth = Double(aspect.exportWidth) * Double(max(1, slideCount)), docHeight = Double(aspect.exportHeight)
        let width = layer.frame.width * docWidth, height = layer.frame.height * docHeight
        let margins = layer.mount?.margins ?? (side: 0, top: 0, bottom: 0)
        let border = layer.kind == .photo ? layer.border * Double(aspect.exportWidth) : 0
        let w = width * (1 + 2 * margins.side) + 2 * border
        let h = height + width * 2 * max(margins.top, margins.bottom) + 2 * border
        let angle = layer.rotation * .pi / 180
        let half = (abs(cos(angle)) * w + abs(sin(angle)) * h) / 2 + (layer.shadow ? 24 : 0)
        let centre = (layer.frame.x + layer.frame.width / 2) * docWidth
        return ((centre - half) / docWidth)...((centre + half) / docWidth)
    }
    public func sliceGeometry(forSlide index: Int) -> DocumentSlice {
        let width = Double(aspect.exportWidth)
        let height = Double(aspect.exportHeight)
        let originX = Double(index) * width
        return DocumentSlice(x: originX, y: 0, width: width, height: height)
    }
}

public extension CanvasDocument {
    init(from carousel: ResolvedCarousel, photos: [AssetID: PhotoRecord]) {
        let h = Double(carousel.aspect.exportHeight), w = Double(carousel.aspect.exportWidth)
        var layers: [DocumentLayer] = []
        for slide in carousel.slides { for (n, e) in slide.elements.enumerated() {
            let frame = UnitRect(x: (Double(slide.index) + e.frame.x) / Double(max(1, carousel.slides.count)), y: e.frame.y, width: e.frame.width / Double(max(1, carousel.slides.count)), height: e.frame.height)
            let kind: DocumentLayer.Kind = switch e.kind {
            case .photo: .photo
            case .text, .stamp: .text
            case .frame: .frame
            case .tape: .sticker
            }
            let isText = e.kind == .text || e.kind == .stamp
            layers.append(DocumentLayer(id: "s\(slide.index)-\(n)", kind: kind, frame: frame, rotation: e.rotationDegrees,
                                        z: e.zIndex, opacity: e.opacity, slideHint: slide.index, assetID: e.assetID,
                                        crop: e.crop, adjustments: e.adjustments, border: e.border, shadow: e.shadow,
                                        cornerRadius: e.cornerRadius, string: e.text,
                                        fontID: isText ? (e.kind == .stamp ? "DSEG7Classic-Bold" : e.fontID) : nil,
                                        size: isText ? (e.kind == .stamp ? h * e.frame.height * 0.9 : e.fontSize) : nil,
                                        colour: isText ? (e.kind == .stamp ? "#FF851F" : e.textColor) : nil,
                                        alignment: isText ? (e.kind == .stamp ? nil : e.alignment) : nil,
                                        tracking: isText ? e.letterSpacing : nil,
                                        lineHeight: isText ? e.lineSpacing : nil,
                                        shapeKind: e.kind == .tape ? "legacy-tape" : e.kind == .stamp ? "legacy-stamp" : nil,
                                        frameAssetID: e.frameAssetID,
                                        textRole: isText ? e.textRole : nil,
                                        lineCount: isText ? e.numberOfLines : nil))
        } }
        let variants = carousel.slides.map(\.variant)
        let templateIDs = variants.compactMap { variant -> String? in
            guard let variant, variant.hasPrefix("template.") else { return nil }
            return String(variant.dropFirst("template.".count))
        }
        let templateID = templateIDs.first.flatMap { id in templateIDs.allSatisfy { $0 == id } ? id : nil }
        self.init(id: carousel.id, aspect: carousel.aspect, slideCount: carousel.slides.count,
                  seamless: Self.containsTemplateSeam(carousel.slides), background: .colour("#F4F1EA"), layers: layers, templateID: templateID, sourcePlanID: carousel.id,
                  slideBackgrounds: carousel.slides.map(\.background), slideGrain: carousel.slides.map(\.grain), slideFilmEdges: carousel.slides.map(\.filmEdge), seed: carousel.seed,
                  slideVariants: variants)
        _ = photos; _ = w
    }

    /// Template slots can intentionally span slide boundaries. The resolved form contains a clipped fragment
    /// on each page; recover that authored continuity so document slicing and edit affordances keep it intact.
    private static func containsTemplateSeam(_ slides: [ResolvedSlide]) -> Bool {
        guard slides.contains(where: { $0.variant?.hasPrefix("template.") == true }), slides.count > 1 else { return false }
        let count = Double(slides.count)
        for index in 0..<(slides.count - 1) {
            let boundary = Double(index + 1) / count
            for left in slides[index].elements where left.kind == .photo {
                guard let leftID = left.assetID, let leftCrop = left.crop,
                      abs((Double(index) + left.frame.x + left.frame.width) / count - boundary) < 1e-5 else { continue }
                for right in slides[index + 1].elements where right.kind == .photo && right.assetID == leftID {
                    guard let rightCrop = right.crop,
                          abs((Double(index + 1) + right.frame.x) / count - boundary) < 1e-5,
                          abs(left.frame.y - right.frame.y) < 1e-5,
                          abs(left.frame.height - right.frame.height) < 1e-5,
                          abs(left.rotationDegrees - right.rotationDegrees) < 1e-5,
                          abs(leftCrop.y - rightCrop.y) < 1e-5,
                          abs(leftCrop.height - rightCrop.height) < 1e-5,
                          abs(leftCrop.x + leftCrop.width - rightCrop.x) < 1e-4 else { continue }
                    return true
                }
            }
        }
        return false
    }
}
