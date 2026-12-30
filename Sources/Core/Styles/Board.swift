import Foundation

/// A strip of slides being laid out. Everything is placed in export pixels from the strip's top-left corner,
/// so an object crosses a cut simply by being put there. The board is what keeps that safe: no cut runs
/// through a person, and nothing is pinned over a face.
struct Board {
    let story: StyleStory
    let W: Double
    let H: Double
    private(set) var slides = 0
    var layers: [DocumentLayer] = []
    var rng: SeededRandom
    /// Faces already on the board, slightly enlarged. Later objects keep off them.
    private(set) var faces: [Box] = []
    /// Words already on the board. Stickers keep off them too.
    private(set) var words: [Box] = []
    /// Photos not placed yet, in story order.
    private(set) var queue: [StylePhoto]
    private(set) var used: [StylePhoto] = []
    /// Whole bodies already on the board. Titles look for a place clear of them; stickers may overlap a leg.
    private(set) var bodies: [Box] = []
    /// Photos on the board, the part of each that shows and how light it is, in the order they were laid down. A
    /// block of colour has no tones: whoever put words on it chose their colour.
    private var views: [(tones: [Double]?, crop: UnitRect, box: Box)] = []
    /// How often each waiting photo has been passed over, so nothing is left behind until the end.
    private var skipped: [AssetID: Int] = [:]
    private var announced = 0
    private var lifted: Set<AssetID> = []
    private var recentStickers: [String] = []
    private var backgrounds: [String] = []
    private var grain: [Double] = []
    private var z = 0

    init(_ story: StyleStory, style: String) {
        self.story = story; queue = story.photos
        W = Double(story.aspect.exportWidth); H = Double(story.aspect.exportHeight)
        rng = SeededRandom(seed: story.seed ^ SeededRandom.seed(style))
    }

    // MARK: Slides

    static let maxSlides = 20
    var hasPhotos: Bool { !queue.isEmpty }
    var hasRoom: Bool { slides < Self.maxSlides }
    /// Adds a slide and returns the x of its left edge.
    @discardableResult mutating func addSlide(_ ground: String, grain: Double = 0) -> Double {
        backgrounds.append(ground); self.grain.append(grain); slides += 1
        return Double(slides - 1) * W
    }
    mutating func setGround(_ ground: String, slide: Int) { if backgrounds.indices.contains(slide) { backgrounds[slide] = ground } }

    func document(style: String) -> CanvasDocument {
        let width = W * Double(max(1, slides))
        let placed = layers.map { layer -> DocumentLayer in
            var layer = layer
            let f = layer.frame
            layer.slideHint = min(slides - 1, max(0, Int((f.x + f.width / 2) / W)))
            layer.frame = UnitRect(x: f.x / width, y: f.y / H, width: f.width / width, height: f.height / H)
            return layer
        }
        return CanvasDocument(id: "style-\(style)", aspect: story.aspect, slideCount: slides, seamless: true, layers: placed,
                              templateID: "style.\(style)", version: "document-1", slideBackgrounds: backgrounds,
                              slideGrain: grain, slideFilmEdges: [], seed: String(story.seed, radix: 16))
    }

    // MARK: Taking photos

    /// The shapes a photo may be cropped to. It keeps about three quarters of itself, and a landscape is never made
    /// into a portrait: the view at its sides is what it is a photo of.
    static func shapes(_ p: StylePhoto) -> ClosedRange<Double> {
        let keep = p.isWide ? 0.745 : 0.7
        return min(p.aspect, max(p.isWide ? 1 : 0, p.aspect * keep))...(p.aspect / keep)
    }
    /// The largest box inside this one that the photo can fill without losing more than that.
    static func whole(_ p: StylePhoto, in box: Box) -> Box {
        let shape = box.w / box.h, wanted = min(max(shape, shapes(p).lowerBound), shapes(p).upperBound)
        guard abs(wanted - shape) > 0.004 else { return box }
        let w = wanted > shape ? box.w : box.h * wanted, h = wanted > shape ? box.w / wanted : box.h
        return Box(x: box.x + (box.w - w) / 2, y: box.y + (box.h - h) / 2, w: w, h: h)
    }

    /// How well a photo fills a box of this shape: 0 is untouched, and cutting into people costs far more.
    static func fitCost(_ p: StylePhoto, _ boxAspect: Double) -> Double {
        let crop = CropPlanner.cover(imageAspect: p.aspect, boxAspect: boxAspect, features: p.features)
        var cost = 1 - crop.width * crop.height
        if !CropPlanner.facesFit(p.features, crop: crop) { cost += 1.4 }
        if !shapes(p).contains(boxAspect) { cost += 0.6 }
        return cost
    }

    /// The next photo that suits the box, looking a few ahead so the story stays in order.
    mutating func take(_ boxAspect: Double, ahead: Int = 4, prefer kind: StylePhoto.Kind? = nil, max cost: Double = .infinity,
                       where allowed: (StylePhoto) -> Bool = { _ in true }) -> StylePhoto? {
        // Never reach into tomorrow while today still has photos waiting, unless nothing else will do.
        let today = queue.first?.day
        let window = upcoming(ahead).enumerated().filter { allowed($0.element) }.map { offset, photo in
            (offset, Self.fitCost(photo, boxAspect) + 0.07 * Double(offset) - 0.12 * Double(skipped[photo.id, default: 0]) + (kind != nil && photo.kind != kind ? 0.25 : 0)
             + (photo.day != nil && today != nil && photo.day != today && offset < queue.count - 1 ? 0.75 : 0))
        }
        guard let best = window.min(by: { $0.1 < $1.1 }), best.1 <= cost else { return nil }
        for passed in queue.prefix(best.0) { skipped[passed.id, default: 0] += 1 }
        let photo = queue.remove(at: best.0)
        used.append(photo)
        return photo
    }
    /// The day to announce when this photo opens a new one. Days only move forward.
    mutating func newDay(_ photo: StylePhoto?) -> StoryFacts.Day? {
        guard let number = photo?.day, number > announced, let day = story.facts.day(number) else { return nil }
        announced = number
        // Named for where this photo was taken, or not at all: a day can start in one town and end in another.
        return StoryFacts.Day(number: day.number, date: day.date, town: photo?.town, photoCount: day.photoCount, first: day.first, last: day.last)
    }
    /// The waiting photos a look may choose from right now: only the next one when the order is fixed.
    func upcoming(_ count: Int) -> ArraySlice<StylePhoto> { queue.prefix(story.keepOrder ? 1 : count) }
    mutating func putBack(_ photo: StylePhoto) { used.removeAll { $0.id == photo.id }; queue.insert(photo, at: 0) }

    // MARK: Placing photos

    struct PhotoLook {
        var rotation = 0.0, mount: PhotoMount?, mountColour: String?, border = 0.0, shadow = true
        var mask: Mask?, corner: Double?, caption: String?, captionFont = "font-gochihand", captionColour = "#2B2B33"
        var adjustments: PhotoAdjustments?, zoom = 1.0
    }

    /// Places a photo in a box, sliding the box off any cut that would run through a person or a face it
    /// would cover. Returns where it ended up.
    @discardableResult
    mutating func photo(_ p: StylePhoto, _ box: Box, _ look: PhotoLook = PhotoLook(), slide allowed: Double = 0) -> Box {
        // Whatever a look asks for, the photo keeps its shape. Round and heart-shaped windows are small and meant to crop.
        let given = box
        var box = look.mask == nil || look.mask == .arch ? Self.whole(p, in: box) : box
        if box != given, cutsSomeone(p, CropPlanner.cover(imageAspect: p.aspect, boxAspect: box.w / box.h, features: p.features), box) {
            // Its new shape puts somebody on the cut, so it stays on the slide that holds more of it.
            let slide = ((given.x + given.w / 2 - 1) / W).rounded(.down) * W, lo = max(given.x, slide + 0.05 * W), hi = min(given.x + given.w, slide + 0.95 * W)
            box = Self.whole(p, in: Box(x: lo, y: given.y, w: hi - lo, h: given.h))
        }
        var crop = CropPlanner.cover(imageAspect: p.aspect, boxAspect: box.w / box.h, features: p.features)
        if look.zoom > 1 { crop = Self.zoom(crop, by: look.zoom, toward: CropPlanner.focus(p.features)) }
        let steps: [Double] = allowed > 0 ? stride(from: 0.0, through: allowed, by: 24).flatMap { (d: Double) -> [Double] in d == 0 ? [0] : [-d, d] } : [0]
        let placed = steps.lazy.map { Box(x: box.x + $0, y: box.y, w: box.w, h: box.h) }
            .first { candidate in !cutsSomeone(p, crop, candidate) && !covers(candidate) } ?? Self.inside(box, W)
        let final = allowed > 0 ? placed : box
        var look = look
        if let caption = look.caption { look.caption = fresh(caption); if look.caption?.isEmpty == true { look.caption = nil } }
        layers.append(DocumentLayer(id: nextID("photo"), kind: .photo, frame: UnitRect(x: final.x, y: final.y, width: final.w, height: final.h),
                                    rotation: look.rotation, z: nextZ(), assetID: p.id, crop: crop, adjustments: look.adjustments,
                                    border: look.border, shadow: look.shadow, mask: look.mask, cornerRadius: look.corner,
                                    string: look.caption, fontID: look.caption == nil ? nil : look.captionFont,
                                    colour: look.caption == nil ? nil : look.captionColour, mount: look.mount, mountColour: look.mountColour))
        views.append((p.features?.tones, crop, final))
        for f in CropPlanner.facesOnCanvas(p.features, crop: crop, frame: final) {
            faces.append(Box(x: f.x - f.w * 0.2, y: f.y - f.h * 0.35, w: f.w * 1.4, h: f.h * 1.6))
        }
        for h in p.features?.humans ?? [] where h.height >= 0.1 {
            let body = Box(x: final.x + (h.x - crop.x) / crop.width * final.w, y: final.y + (h.y - crop.y) / crop.height * final.h,
                           w: h.width / crop.width * final.w, h: h.height / crop.height * final.h).intersection(final)
            if body.area > 0 { bodies.append(body) }
        }
        // On a plate of food or a sign, the plate or the sign is who the picture is of.
        if p.kind == .detail, let s = p.features?.salientRegions.max(by: { $0.width * $0.height < $1.width * $1.height }) {
            let subject = Box(x: final.x + (s.x - crop.x) / crop.width * final.w, y: final.y + (s.y - crop.y) / crop.height * final.h,
                              w: s.width / crop.width * final.w, h: s.height / crop.height * final.h).intersection(final)
            if subject.area > 0 { bodies.append(subject) }
        }
        return final
    }

    static func zoom(_ crop: UnitRect, by factor: Double, toward focus: UnitRect?) -> UnitRect {
        let w = crop.width / factor, h = crop.height / factor
        let cx = focus.map { $0.x + $0.width / 2 } ?? crop.x + crop.width / 2, cy = focus.map { $0.y + $0.height / 2 } ?? crop.y + crop.height / 2
        return UnitRect(x: min(max(crop.x, cx - w / 2), crop.x + crop.width - w), y: min(max(crop.y, cy - h / 2), crop.y + crop.height - h), width: w, height: h)
    }

    /// Moves a box so it lies on one slide.
    private static func inside(_ box: Box, _ W: Double) -> Box {
        let slide = ((box.x + box.w / 2) / W).rounded(.down), margin = min(40, max(0, (W - box.w) / 2))
        return Box(x: min(max(box.x, slide * W + margin), (slide + 1) * W - box.w - margin), y: box.y, w: box.w, h: box.h)
    }

    /// True when a cut inside the box passes through someone in the photo.
    func cutsSomeone(_ p: StylePhoto, _ crop: UnitRect, _ box: Box) -> Bool {
        // Vision misses people who are lying down or turned away; with anyone in the frame its salient region
        // stands in for them.
        // It also undercounts a crowd, so a group is never split at all.
        let crowd = max(p.faces.count, p.features?.humans.filter { $0.height >= 0.08 }.count ?? 0) > 2
        let subject = p.kind == .people ? p.features?.salientRegions.max { $0.width * $0.height < $1.width * $1.height } : nil
        var seam = (box.x / W).rounded(.down) * W + W
        while seam < box.x + box.w - 1 {
            if seam > box.x + 1 {
                if crowd { return true }
                let x = crop.x + (seam - box.x) / box.w * crop.width
                if CropPlanner.cutsPerson(atX: x, p.features) { return true }
                if let subject, subject.width < 0.9, x > subject.x + 0.06 * subject.width, x < subject.x + 0.94 * subject.width { return true }
                // A sliver left over on the next slide looks like a mistake.
                if min(seam - box.x, box.x + box.w - seam) < 70 { return true }
            }
            seam += W
        }
        return false
    }
    func covers(_ box: Box) -> Bool { faces.contains { $0.intersection(box).area > 0.12 * $0.area } }
    /// True when the box would hide a good part of someone.
    func hides(_ box: Box) -> Bool { bodies.contains { $0.intersection(box).area > 0.22 * $0.area } }
    func isOpen(_ box: Box) -> Bool { isClear(box) && !bodies.contains { $0.intersection(box).area > 0.03 * box.area } }
    func isClear(_ box: Box) -> Bool { !faces.contains { $0.intersection(box).area > 0 } && !words.contains { $0.intersection(box).area > 0 } }

    /// A photo whose subject can be lifted out as a sticker: one person or a close pair, sharp enough, with
    /// room around them so no arm is sliced off by the edge of the frame.
    static func stickerBody(_ p: StylePhoto) -> UnitRect? {
        guard let f = p.features, f.humans.count <= 2, (1...2).contains(f.faces.count),
              let largest = f.humans.max(by: { $0.height * $0.width < $1.height * $1.width }) else { return nil }
        let body = CropPlanner.union(f.humans.filter { $0.height > largest.height * 0.5 })
        guard body.height >= 0.26, body.width < 0.62, body.x > 0.1, body.x + body.width < 0.9, body.y > 0.02,
              body.height * Double(p.pixelHeight) >= 700 else { return nil }
        return body
    }
    /// A cut-out of someone, `height` slides-heights tall and centred on `slide`, for the editor's sticker sheet.
    static func stickerLayer(_ p: StylePhoto, id: String, slide: Int, in document: CanvasDocument, z: Int) -> DocumentLayer? {
        let story = StyleStory(photos: [p], facts: StoryFacts(place: nil, country: nil, towns: [], days: [], rollCount: 0, span: nil), seed: 1, aspect: document.aspect)
        var board = Board(story, style: "sticker")
        board.addSlide("ground:paper")
        guard board.cutout(p, height: board.H * 0.36, at: [(board.W / 2, board.H * 0.5)]), var layer = board.layers.first else { return nil }
        let count = Double(document.slideCount), f = layer.frame
        layer.id = id; layer.z = z; layer.slideHint = slide
        layer.frame = UnitRect(x: (Double(slide) + f.x / board.W) / count, y: f.y / board.H, width: f.width / board.W / count, height: f.height / board.H)
        return layer
    }
    /// Someone from the story who is not a sticker yet and is not in the photos given.
    func person(avoiding near: [StylePhoto?], turn: Int) -> StylePhoto? {
        let ids = Set(near.compactMap { $0?.id }).union(lifted)
        let people = (story.photos + story.bench).filter { !ids.contains($0.id) && Self.stickerBody($0) != nil }
        return people.isEmpty ? nil : people[(turn * 5 + 2) % people.count]
    }
    /// Pins a cut-out at the first centre that is free, `height` tall from head to foot. Someone cut off by their
    /// own photo's lower edge stands on the bottom of the slide, where that edge does not show.
    @discardableResult
    mutating func cutout(_ p: StylePhoto, height: Double, at spots: [(x: Double, y: Double)], rotation: Double = 0) -> Bool {
        guard let body = Self.stickerBody(p) else { return false }
        let standing = body.y + body.height > 0.95
        // Outstretched arms reach well past the box Vision draws around a body.
        let x0 = max(0, body.x - body.width * 0.7), x1 = min(1, body.x + body.width * 1.7)
        let y0 = max(0, body.y - body.height * 0.12), y1 = min(1, body.y + body.height * 1.06)
        let crop = UnitRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        let scale = height / (body.height * Double(p.pixelHeight)) , pw = Double(p.pixelWidth) * scale, ph = Double(p.pixelHeight) * scale
        let bw = body.width * pw
        guard bw < W * 0.62 else { return false }
        for spot in spots {
            let y = standing ? H - height / 2 + 4 : spot.y, seen = Box(x: spot.x - bw / 2, y: y - height / 2, w: bw, h: height)
            let reach = Box(x: seen.x - bw * 0.25, y: seen.y, w: bw * 1.5, h: height)
            guard !words.contains(where: { $0.intersection(reach).area > 0 }), isClear(seen), !hides(seen) else { continue }
            let left = seen.x - (body.x - x0) * pw, top = seen.y - (body.y - y0) * ph
            layers.append(DocumentLayer(id: nextID("cutout"), kind: .photo, frame: UnitRect(x: left, y: top, width: crop.width * pw, height: crop.height * ph),
                                        rotation: standing ? 0 : rotation, z: nextZ(), assetID: p.id, crop: crop, border: 0.009, shadow: true, mask: .cutout))
            faces.append(Box(x: seen.x + bw * 0.15, y: seen.y, w: bw * 0.7, h: height * 0.4)); lifted.insert(p.id)
            return true
        }
        return false
    }

    // MARK: Saying things once

    private static let mostMentions = 2
    /// What a reader has already been told, in lower case.
    private var told: [String: Int] = [:]
    /// Names that wear out: the title, the towns, the region, the weekdays.
    private lazy var names: [String] = {
        let facts = story.facts
        let all = [facts.title, facts.place, facts.country].compactMap { $0 } + facts.towns + facts.days.compactMap(\.town) + facts.days.map(\.weekday) + facts.days.map(\.short) + story.photos.compactMap(\.town)
        return Array(Set(all.map { $0.lowercased() })).filter { $0.count > 2 }.sorted { $0.count == $1.count ? $0 < $1 : $0.count > $1.count }
    }()

    /// The words as they may be printed. A place, a title or a weekday is said at most twice in a carousel; after
    /// that its part of the line is dropped, or replaced with something else that is true of the latest photo.
    mutating func fresh(_ words: String) -> String {
        let separators = ["|", "\n", "  ·  ", " · ", "  —  ", " — ", "   ", ", "]
        guard let separator = separators.first(where: { words.contains($0) }) else { return worn(words) ? another(like: words) : words }
        let parts = words.components(separatedBy: separator)
        if separator == "|" { return parts.map { $0.isEmpty ? $0 : fresh($0) }.joined(separator: separator) }
        let kept = parts.filter { !worn($0) }
        return kept.isEmpty ? another(like: words) : kept.joined(separator: separator)
    }
    /// Counts a mention, and says whether it was one too many.
    private mutating func worn(_ part: String) -> Bool {
        let lower = part.lowercased()
        let found = names.filter { name in
            guard let found = lower.range(of: name) else { return false }
            let before = found.lowerBound == lower.startIndex ? nil : lower[lower.index(before: found.lowerBound)], after = found.upperBound == lower.endIndex ? nil : lower[found.upperBound]
            return !(before?.isLetter ?? false) && !(after?.isLetter ?? false)
        }
        // "Monday in Munnar" is a mention of both. A line that is dropped was never read, so it does not count.
        guard !found.contains(where: { told[$0, default: 0] >= Self.mostMentions }) else { return true }
        for name in found { told[name, default: 0] += 1 }
        return false
    }
    /// The date instead of a worn-out weekday, if nobody has read it yet. Otherwise nothing: a gap says less than a
    /// line that makes no sense where it stands.
    private mutating func another(like words: String) -> String {
        let photo = used.last, day = story.facts.day(photo?.day)
        guard let choice = day?.short, story.facts.days.contains(where: { words.lowercased() == $0.weekday.lowercased() }), told[choice.lowercased(), default: 0] == 0 else { return "" }
        told[choice.lowercased(), default: 0] += 1
        if words == words.uppercased() { return choice.uppercased() }
        return words == words.lowercased() ? choice.lowercased() : choice.prefix(1).uppercased() + choice.dropFirst()
    }

    // MARK: Words and stickers

    /// How light the photos are where a box lies over them, and how much that varies. Nil when it is mostly on the page.
    func light(under box: Box) -> (mean: Double, spread: Double)? { Tone.light(under: box, views) }

    /// One line of type sized to its box.
    @discardableResult
    mutating func line(_ string: String, font: String, _ box: Box, colour: String, align: String = "center", size: Double? = nil, tracking: Double? = nil,
                       rotation: Double = 0, fill: String? = nil, corner: Double? = nil, outline: Double? = nil, shadow: Bool = false,
                       opacity: Double = 1, role: String? = nil) -> Box {
        let string = fresh(string)
        guard !string.isEmpty else { return box }
        var colour = colour, shadow = shadow
        // Cream letters vanish in a white sky. Over a photo, words are whichever of light and dark can be read there.
        if fill == nil, let under = light(under: box), abs(Tone.light(colour) - under.mean) < 0.36 {
            colour = under.mean > 0.52 ? "#17171A" : "#FFFFFF"
            shadow = shadow && under.mean <= 0.52
        }
        layers.append(DocumentLayer(id: nextID("text"), kind: .text, frame: UnitRect(x: box.x, y: box.y, width: box.w, height: box.h), rotation: rotation,
                                    z: nextZ(), opacity: opacity, border: outline ?? 0, shadow: shadow, cornerRadius: corner, string: string, fontID: font,
                                    size: size ?? box.h, colour: colour, alignment: align, tracking: tracking, shapeKind: "line", fill: fill,
                                    stroke: outline == nil ? nil : colour, textRole: role))
        words.append(box)
        return box
    }
    /// A paragraph, wrapped by the renderer.
    mutating func text(_ string: String, font: String, _ box: Box, size: Double, colour: String, align: String = "left", leading: Double = 6) {
        let string = fresh(string)
        guard !string.isEmpty else { return }
        layers.append(DocumentLayer(id: nextID("text"), kind: .text, frame: UnitRect(x: box.x, y: box.y, width: box.w, height: box.h),
                                    z: nextZ(), string: string, fontID: font, size: size, colour: colour, alignment: align, lineHeight: leading, textRole: "caption"))
        words.append(box)
    }
    /// A chat bubble as wide as its words.
    @discardableResult
    mutating func bubble(_ string: String, x: Double, y: Double, mine: Bool = false, height: Double = 78, right: Bool = false) -> Box {
        let w = Self.width(string, height * 0.46) + height * 0.95
        let box = Box(x: right ? x - w : x, y: y, w: w, h: height)
        return line(string, font: "font-inter@500", box, colour: mine ? "#FFFFFF" : "#17171A", size: height * 0.46, fill: mine ? "#1F87FF" : "#FFFFFF", corner: 0.46, shadow: true)
    }
    /// A rough width for a sentence set in the interface face.
    static func width(_ s: String, _ size: Double) -> Double { s.reduce(0) { $0 + ("iljt.,'!:| ’".contains($1) ? 0.3 : "mwMW".contains($1) ? 0.86 : 0.56) } * size }

    /// `under` puts backing paper below every photo on the strip, including the ones on the slide before.
    @discardableResult
    mutating func art(_ id: String, _ box: Box, rotation: Double = 0, text: String? = nil, tint: String? = nil, font: String? = nil,
                      opacity: Double = 1, blend: String? = nil, counts: Bool = false, under: Bool = false) -> Box {
        // Bands and routes belong to the page, not to the hand that rearranges it.
        let text = text.map { ["trail", "swatches", "receipt"].contains(id) ? $0 : fresh($0) }
        let fixed = ["airmail", "sprockets", "checker", "trail", "viewfinder"].contains(id)
        layers.append(DocumentLayer(id: nextID("art"), kind: .sticker, frame: UnitRect(x: box.x, y: box.y, width: box.w, height: box.h), rotation: rotation,
                                    z: under ? nextZ() - 100_000 : nextZ(), opacity: opacity, locked: fixed, assetID: AssetID(rawValue: "art-\(id)"), string: text, fontID: font,
                                    stickerTint: tint, textureBlend: blend))
        if counts { words.append(box) }
        return box
    }
    /// Pins a sticker at the first of `spots` (centres) that is off every face and word. Nothing is better than a sticker on a face.
    @discardableResult
    mutating func pin(_ id: String, w: Double, h: Double, at spots: [(x: Double, y: Double)], rotation: Double = 0, text: String? = nil,
                      tint: String? = nil, font: String? = nil, opacity: Double = 1) -> Bool {
        guard let spot = spots.first(where: { isClear(Box(x: $0.x - w / 2, y: $0.y - h / 2, w: w, h: h)) }) else { return false }
        art(id, Box(x: spot.x - w / 2, y: spot.y - h / 2, w: w, h: h), rotation: rotation, text: text, tint: tint, font: font, opacity: opacity)
        words.append(Box(x: spot.x - w / 2, y: spot.y - h / 2, w: w, h: h))
        return true
    }
    mutating func shape(_ box: Box, _ fill: String, rotation: Double = 0, kind: String = "rect", opacity: Double = 1) {
        views.append((nil, UnitRect(x: 0, y: 0, width: 1, height: 1), box))
        layers.append(DocumentLayer(id: nextID("shape"), kind: .shape, frame: UnitRect(x: box.x, y: box.y, width: box.w, height: box.h),
                                    rotation: rotation, z: nextZ(), opacity: opacity, shapeKind: kind, fill: fill))
    }

    // MARK: Small helpers

    private static let drawn = ["smiley", "daisy", "sun", "butterfly", "cherry", "cloud", "leaf", "bolt"]
    /// A drawn sticker that has not been used lately.
    mutating func nextSticker() -> String {
        let fresh = Self.drawn.filter { !recentStickers.contains($0) }, choice = pick(fresh)
        recentStickers = Array((recentStickers + [choice]).suffix(5))
        return choice
    }

    mutating func tilt(_ most: Double) -> Double { rng.range(-most, most) }
    /// One of a look's colourways, the same one all the way through.
    func colourway<T>(_ choices: [T]) -> T { choices[Int((story.facts.seed >> 8) % UInt64(choices.count))] }
    mutating func pick<T>(_ values: [T]) -> T { values[Int(rng.next() % UInt64(values.count))] }
    private mutating func nextZ() -> Int { z += 1; return z }
    private var serial: Int { layers.count }
    private func nextID(_ kind: String) -> String { "\(kind)-\(serial)" }
}

/// How light things are, so words can be told from what they lie on.
enum Tone {
    /// 0 for black, 1 for white.
    static func light(_ hex: String) -> Double {
        guard hex.count >= 7, let v = Int(hex.dropFirst().prefix(6), radix: 16) else { return 0.5 }
        return (0.2126 * Double(v >> 16 & 255) + 0.7152 * Double(v >> 8 & 255) + 0.0722 * Double(v & 255)) / 255
    }
    static func light(under box: Box, _ photos: [(tones: [Double]?, crop: UnitRect, box: Box)]) -> (mean: Double, spread: Double)? {
        var seen: [Double] = [], missed = 0
        for row in 0..<4 {
            for column in 0..<12 {
                let x = box.x + (Double(column) + 0.5) / 12 * box.w, y = box.y + (Double(row) + 0.5) / 4 * box.h
                guard let top = photos.last(where: { x >= $0.box.x && x < $0.box.x + $0.box.w && y >= $0.box.y && y < $0.box.y + $0.box.h }) else { missed += 1; continue }
                guard let tones = top.tones, tones.count == 64 else { return nil }
                let px = top.crop.x + (x - top.box.x) / top.box.w * top.crop.width, py = top.crop.y + (y - top.box.y) / top.box.h * top.crop.height
                seen.append(tones[min(7, max(0, Int(py * 8))) * 8 + min(7, max(0, Int(px * 8)))])
            }
        }
        guard seen.count > missed else { return nil }
        let mean = seen.reduce(0, +) / Double(seen.count)
        return (mean, (seen.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(seen.count)).squareRoot())
    }
}

/// Colours pulled from a photo's own measured colour.
enum PhotoTone {
    /// The photo's hue at a chosen lightness and strength, as "#RRGGBB".
    static func hex(_ c: ColorProfile?, lightness: Double, chroma: Double) -> String {
        guard let c else { return lightness > 50 ? "#EDE7DB" : "#2B2A28" }
        let strength = hypot(c.a, c.b), a = strength < 1 ? 0.3 : c.a / strength, b = strength < 1 ? 0.95 : c.b / strength
        // Fog has a hue too, but nobody saw it: the greyer the photo, the quieter its ground.
        let amount = chroma * min(1, max(0.25, strength / 9))
        return rgb(l: lightness, a: a * amount, b: b * amount)
    }
    static func rgb(l: Double, a: Double, b: Double) -> String {
        let fy = (l + 16) / 116, fx = fy + a / 500, fz = fy - b / 200
        func inverse(_ t: Double) -> Double { t > 6.0 / 29 ? t * t * t : 3 * pow(6.0 / 29, 2) * (t - 4.0 / 29) }
        let x = 0.95047 * inverse(fx), y = inverse(fy), z = 1.08883 * inverse(fz)
        let linear = [3.2406 * x - 1.5372 * y - 0.4986 * z, -0.9689 * x + 1.8758 * y + 0.0415 * z, 0.0557 * x - 0.2040 * y + 1.0570 * z]
        return "#" + linear.map { v -> String in
            let u = min(1, max(0, v)), s = u <= 0.0031308 ? 12.92 * u : 1.055 * pow(u, 1 / 2.4) - 0.055
            return String(format: "%02X", Int((s * 255).rounded()))
        }.joined()
    }
}
