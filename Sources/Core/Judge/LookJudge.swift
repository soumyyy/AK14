import Foundation

/// Looks at a finished carousel the way an editor would before anyone else sees it. It works on the laid-out
/// document, so many versions can be tried before one is drawn.
///
/// Every rule here is written down and readable. Nothing is learned from anyone's ratings, and its reasons stay
/// inside the app: people see better carousels, not a list of faults.
public enum LookJudge {
    public static let version = "judge-1"

    public enum Fault: String, Codable, Sendable, CaseIterable {
        case cropped, faceCut, faceCovered, emptyPage, halfEmpty, weakCover, weakPhoto, repeatedPhoto, wordsCollide, wordsOffPage,
             tinyWords, monotony, lookAlikes, weakEnding, tooLong, tooShort, stickerPile, faintWords, wordy, noTitle
    }
    public struct Finding: Codable, Sendable, Equatable {
        public let fault: Fault, slide: Int, cost: Double
        public init(fault: Fault, slide: Int, cost: Double) { self.fault = fault; self.slide = slide; self.cost = cost }
    }
    public struct Verdict: Codable, Sendable, Equatable {
        public var findings: [Finding]
        /// 0…12 for what is good, so two clean versions can still be told apart: strong photos given the room, a
        /// strong opener, and people, places and details in turn.
        public var merit = 0.0
        /// 100 is nothing to complain about.
        public var score: Double { max(0, 100 - findings.reduce(0) { $0 + $1.cost }) }
        public init(findings: [Finding], merit: Double = 0) { self.findings = findings; self.merit = merit }
    }
    /// Below this a look is not shown while there are better ones to show.
    public static let passing = 74.0

    public static func judge(_ document: CanvasDocument, story: StyleStory) -> Verdict {
        let photos = Dictionary((story.photos + story.bench).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let count = document.slideCount, W = Double(document.aspect.exportWidth), H = Double(document.aspect.exportHeight), width = W * Double(max(1, count))
        func box(_ layer: DocumentLayer) -> Box {
            let b = flat(layer)
            // A line set on its side takes the room of its turned shape.
            guard (60...120).contains(abs(layer.rotation)) else { return b }
            return Box(x: b.x + b.w / 2 - b.h / 2, y: b.y + b.h / 2 - b.w / 2, w: b.h, h: b.w)
        }
        func flat(_ layer: DocumentLayer) -> Box { Box(x: layer.frame.x * width, y: layer.frame.y * H, w: layer.frame.width * width, h: layer.frame.height * H) }
        var out: [Finding] = []
        func add(_ fault: Fault, _ slide: Int, _ cost: Double) { out.append(Finding(fault: fault, slide: min(max(0, slide), max(0, count - 1)), cost: cost)) }
        func slide(_ b: Box) -> Int { Int(((b.x + b.w / 2) / W).rounded(.down)) }

        let layers = document.layers.sorted { $0.z < $1.z }, boxes = layers.map(box)
        // A picture that carries a slide, as opposed to a cut-out, a postage stamp or its own twin behind a title.
        var pictures: [(index: Int, photo: StylePhoto, crop: UnitRect, box: Box)] = []
        for (index, layer) in layers.enumerated() where layer.kind == .photo && layer.mask != .cutout {
            guard let id = layer.assetID, let photo = photos[id], let crop = layer.crop, boxes[index].area > 0.035 * W * H else { continue }
            pictures.append((index, photo, crop, boxes[index]))
        }

        // Faces: whole, and in the open.
        for picture in pictures {
            if layers[picture.index].mask == nil, !Board.shapes(picture.photo).widened(by: 0.02).contains(flat(layers[picture.index]).w / flat(layers[picture.index]).h) { add(.cropped, slide(picture.box), 12) }
            var cut = 0.0
            for face in picture.photo.faces where face.box.height * picture.box.h / picture.crop.height > 0.03 * H {
                let f = face.box, c = picture.crop
                let w = max(0, min(f.x + f.width, c.x + c.width) - max(f.x, c.x)), h = max(0, min(f.y + f.height, c.y + c.height) - max(f.y, c.y))
                let seen = w * h / max(f.width * f.height, 1e-9)
                if seen > 0.08, seen < 0.9 { cut += 9 }
            }
            if cut > 0 { add(.faceCut, slide(picture.box), min(18, cut)) }
            for face in CropPlanner.facesOnCanvas(picture.photo.features, crop: picture.crop, frame: picture.box) {
                for above in layers.indices where above > picture.index && !layers[above].locked && layers[above].assetID != picture.photo.id {
                    // Only the middle of a cut-out is a person; the rest of its frame is clear.
                    var b = boxes[above]
                    if layers[above].mask == .cutout { b = Box(x: b.x + b.w * 0.3, y: b.y, w: b.w * 0.4, h: b.h) }
                    if layers[above].kind == .texture || layers[above].opacity < 0.3 { continue }
                    if b.intersection(face).area > 0.3 * face.area { add(.faceCovered, slide(picture.box), 13); break }
                }
            }
        }

        // Pages: something on each, and not all of it in one half.
        let best = story.photos.map(\.strength).max() ?? 1
        for page in 0..<count {
            let area = Box(x: Double(page) * W, y: 0, w: W, h: H)
            var photoArea = 0.0, busy = [false, false, false, false], small = 0
            for (index, layer) in layers.enumerated() where !layer.locked {
                let seen = boxes[index].intersection(area)
                guard seen.area > 0 else { continue }
                if layer.kind == .photo { photoArea += seen.area }
                if layer.kind == .sticker, boxes[index].area < 0.05 * area.area { small += 1 }
                let halves = [Box(x: area.x, y: 0, w: W / 2, h: H), Box(x: area.x + W / 2, y: 0, w: W / 2, h: H), Box(x: area.x, y: 0, w: W, h: H / 2), Box(x: area.x, y: H / 2, w: W, h: H / 2)]
                for (i, half) in halves.enumerated() where seen.intersection(half).area > 0.012 * area.area { busy[i] = true }
            }
            let hasReceipt = layers.contains { $0.assetID?.rawValue == "art-receipt" }
            if photoArea < 0.1 * area.area, !(hasReceipt && page == count - 1) { add(.emptyPage, page, 16) }
            else if busy.contains(false) { add(.halfEmpty, page, page == count - 1 ? 14 : 10) }
            if small > 6 { add(.stickerPile, page, 3 * Double(small - 6)) }
        }

        // Photos: the opener carries most of the weight, then the closer.
        let opener = pictures.filter { slide($0.box) == 0 }.max { $0.box.area < $1.box.area }
        if let opener, !story.keepOrder {
            var cost = 34 * max(0, best - opener.photo.strength - 0.06)
            if opener.photo.kind == .detail { cost += 10 }
            if (opener.photo.features?.meanLuminance ?? 0.5) < 0.2 { cost += 8 }
            if opener.photo.kind == .people, !opener.photo.faces.contains(where: { $0.box.height > 0.045 }) { cost += 7 }
            if cost > 3 { add(.weakCover, 0, min(24, cost)) }
        }
        let floor = median(story.photos.map(\.strength)) - 0.14
        // Someone who picked every photo has already judged them.
        for picture in pictures where !story.isExact && (picture.photo.strength < floor || (picture.photo.features?.sharpness ?? 1) < 0.02) {
            add(.weakPhoto, slide(picture.box), 2 + 6 * min(1, picture.box.area / (W * H)))
        }
        if let closer = pictures.filter({ slide($0.box) == count - 1 }).max(by: { $0.box.area < $1.box.area }), count > 2, !story.isExact, closer.photo.strength < floor + 0.06 { add(.weakEnding, count - 1, 7) }
        var shown: [AssetID: Int] = [:]
        for picture in pictures { shown[picture.photo.id, default: 0] += 1 }
        for (_, times) in shown.sorted(by: { $0.key < $1.key }) where times > 1 { add(.repeatedPhoto, 0, 7 * Double(times - 1)) }

        // Two takes of one scene side by side read as a mistake.
        for (place, one) in pictures.enumerated() {
            for other in pictures[(place + 1)...] where !story.isExact && abs(slide(one.box) - slide(other.box)) <= 1 && one.photo.id != other.photo.id && story.areAlike(one.photo.id, other.photo.id) {
                add(.lookAlikes, slide(other.box), 4)
            }
        }

        // Words: on the page, off each other, big enough for a phone.
        let words = layers.indices.filter { layers[$0].kind == .text }
        var tiny = 0
        for (place, index) in words.enumerated() {
            let b = boxes[index], layer = layers[index]
            if abs(layer.rotation) < 45, b.y < -4 || b.y + b.h > H + 4 || b.x < -4 || b.x + b.w > width + 4 { add(.wordsOffPage, slide(b), 9) }
            if let size = layer.size, layer.shapeKind == "line" {
                // The renderer shrinks a line until it fits its box.
                let natural = Board.width(layer.string ?? "", size), drawn = natural > b.w ? size * b.w / natural : size
                // Frame numbers and folios are furniture; past a handful, small type is a habit.
                if drawn < 21 { tiny += 1; if (5...10).contains(tiny) { add(.tinyWords, slide(b), 1) } }
            }
            for other in words[(place + 1)...] {
                let o = boxes[other], overlap = b.intersection(o).area
                // Two lines sharing a wide box, one set left and one right, are not a collision.
                if overlap > 0.45 * min(b.area, o.area), layers[other].alignment == layer.alignment, layer.fill == nil, layers[other].fill == nil { add(.wordsCollide, slide(b), 8) }
            }
        }

        // Words over a photo: light on light, dark on dark, or lost in what is behind them.
        for index in words where layers[index].fill == nil && abs(layers[index].rotation) < 20 {
            let below = layers.indices.prefix(index).compactMap { i -> (tones: [Double]?, crop: UnitRect, box: Box)? in
                if layers[i].kind == .shape { return (nil, UnitRect(x: 0, y: 0, width: 1, height: 1), boxes[i]) }
                return pictures.first { $0.index == i }.map { ($0.photo.features?.tones, $0.crop, $0.box) }
            }
            guard let under = Tone.light(under: boxes[index], below) else { continue }
            let weight = layers[index].textRole == "title" ? 2.0 : 1.0
            if abs(Tone.light(layers[index].colour ?? "#FFFFFF") - under.mean) < 0.3 { add(.faintWords, slide(boxes[index]), 5 * weight) }
            else if under.spread > 0.2 { add(.faintWords, slide(boxes[index]), 2.5 * weight) }
        }
        // A cover says what this is, unless the look has no words at all.
        let printed = layers.filter { $0.string?.isEmpty == false && !["art-trail", "art-swatches", "art-barcode"].contains($0.assetID?.rawValue ?? "") }
        if !words.isEmpty, !layers.contains(where: { ($0.textRole == "title" || $0.assetID?.rawValue == "art-letters") && ($0.frame.x + $0.frame.width / 2) * Double(count) < 1 }) { add(.noTitle, 0, 9) }
        // People came for the photos. Past about four things to read on a slide, the words are noise.
        let said = Double(printed.reduce(0) { $0 + ($1.string ?? "").split(separator: "|").count }) / Double(max(1, count))
        if said > 4 { add(.wordy, 0, min(24, 4 * (said - 4))) }

        // Rhythm: three pages alike in a row stop the thumb.
        func shape(_ page: Int) -> String {
            pictures.filter { slide($0.box) == page }.map { p in
                let x = ((p.box.x - Double(page) * W) / W * 6).rounded(), y = (p.box.y / H * 6).rounded(), w = (p.box.w / W * 6).rounded(), h = (p.box.h / H * 6).rounded()
                return "\(x),\(y),\(w),\(h)"
            }.sorted().joined(separator: ";")
        }
        let shapes = (0..<count).map(shape)
        if count > 3 { for page in 2..<count where !shapes[page].isEmpty && shapes[page] == shapes[page - 1] && shapes[page] == shapes[page - 2] { add(.monotony, page, 2.5) } }

        if !story.isExact {
            if count > 12 { add(.tooLong, count - 1, 2.5 * Double(count - 12)) }
            if count < 4, story.photos.count >= 10 { add(.tooShort, count - 1, 10) }
        }
        // Merit.
        let areas = pictures.map { min($0.box.area, 2 * W * H) }, total = max(1, areas.reduce(0, +))
        let strength = zip(pictures, areas).reduce(0) { $0 + $1.0.photo.strength * $1.1 } / total
        let worst = story.photos.map(\.strength).min() ?? 0, range = max(0.05, best - worst)
        let kinds = pictures.map(\.photo.kind), turns = zip(kinds, kinds.dropFirst()).filter { $0 != $1 }.count
        var merit = 5 * min(1, max(0, (strength - worst) / range))
        if let opener { merit += 4 * min(1, max(0, (opener.photo.strength - worst) / range)) }
        merit += 3 * min(1, Double(turns) / Double(max(1, kinds.count - 1)) * 1.6)
        return Verdict(findings: out, merit: merit)
    }

    private static func median(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.sorted()[values.count / 2] }
}

extension StyleLibrary {
    /// A look that got through, with what the judge made of it.
    public struct Judged: Sendable {
        public let style: CarouselStyle
        public var document: CanvasDocument
        public var verdict: LookJudge.Verdict
    }

    /// How many looks to offer. More than this is a catalogue, not a choice.
    public static let offered = 8

    /// The looks worth showing, best first. Every look is laid out several ways, and the choice is made over all of
    /// them together: each pick makes the same opener, the same title and the same mood worth less to the next.
    public static func judged(for story: StyleStory, exact: Bool = false, tries: Int = 6, show: Int = offered) -> [Judged] {
        struct Version { let place: Int, style: CarouselStyle, document: CanvasDocument, verdict: LookJudge.Verdict, photo: AssetID?, title: String, cover: String }
        let needed = Set(story.photos.map(\.id))
        var left: [Version] = [], picked: [Judged] = []
        for (place, style) in ranked(for: story).enumerated() {
            for attempt in 0..<max(1, tries) {
                var version = story
                if attempt > 0 { version.seed = SeededRandom.seed(String(story.seed), style.id, String(attempt)) }
                let document = style.compose(version)
                guard document.slideCount > 0, !document.layers.isEmpty else { break }
                if exact, !needed.isSubset(of: Set(document.layers.filter { $0.kind == .photo && $0.mask != .cutout }.compactMap(\.assetID))) { continue }
                let face = front(document)
                left.append(Version(place: place, style: style, document: document, verdict: LookJudge.judge(document, story: story), photo: face.photo, title: face.title, cover: face.shape))
            }
        }
        var openers: [AssetID: Int] = [:], titles: [String: Int] = [:], covers: [String: Int] = [:], moods: [CarouselStyle.Tone: Int] = [:]
        while picked.count < show, !left.isEmpty {
            func value(_ v: Version) -> Double {
                // How well it came out leads; how well the look suits the photos settles what is close.
                v.verdict.score + v.verdict.merit - 0.5 * Double(v.place) - 7 * Double(v.photo.map { openers[$0, default: 0] } ?? 0)
                    - 4 * Double(titles[v.title, default: 0]) - 7 * Double(covers[v.cover, default: 0]) - 6 * Double(moods[v.style.tone, default: 0])
            }
            let values = left.map(value), best = left.indices.max { values[$0] == values[$1] ? $0 > $1 : values[$0] < values[$1] }!
            let choice = left[best]
            // Someone with difficult photos still gets a choice, but never a page of poor ones.
            if choice.verdict.score < LookJudge.passing, picked.count >= 5 { left.remove(at: best); continue }
            picked.append(Judged(style: choice.style, document: choice.document, verdict: choice.verdict))
            if let photo = choice.photo { openers[photo, default: 0] += 1 }
            titles[choice.title, default: 0] += 1; covers[choice.cover, default: 0] += 1; moods[choice.style.tone, default: 0] += 1
            left.removeAll { $0.style.id == choice.style.id }
        }
        return picked
    }

    /// The same look laid out again so that it is plainly different from `current`, and no worse than it has to be.
    /// Nil when these photos leave nothing to change.
    public static func remix(_ style: CarouselStyle, story: StyleStory, from current: CanvasDocument, seeds: [UInt64]) -> CanvasDocument? {
        let needed = Set(story.photos.map(\.id))
        func photos(_ d: CanvasDocument) -> [AssetID] { d.layers.filter { $0.kind == .photo && $0.mask != .cutout }.compactMap(\.assetID) }
        func words(_ d: CanvasDocument) -> [String] { d.layers.compactMap(\.string) }
        let before = front(current)
        var best: (document: CanvasDocument, value: Double)?
        for seed in seeds {
            var version = story
            version.seed = seed
            let next = style.compose(version)
            guard next.slideCount > 0, !next.layers.isEmpty, !story.isExact || needed.isSubset(of: Set(photos(next))) else { continue }
            let after = front(next)
            // What someone would notice: the opener, the colours, the cover's words and shape, then everything after it.
            var change = 0.0
            if after.photo != before.photo { change += 6 }
            if next.slideBackgrounds != current.slideBackgrounds { change += 4 }
            if after.title != before.title { change += 3 }
            if after.shape != before.shape { change += 3 }
            if photos(next) != photos(current) { change += 2 }
            if words(next) != words(current) { change += 1 }
            guard change >= 2 else { continue }
            let verdict = LookJudge.judge(next, story: story), value = verdict.score + verdict.merit + change
            if best == nil || value > best!.value { best = (next, value) }
        }
        return best?.document
    }

    private static func front(_ document: CanvasDocument) -> (photo: AssetID?, title: String, shape: String) {
        let first = document.layers(onSlide: 0), area = { (l: DocumentLayer) in l.frame.width * l.frame.height }
        return (first.filter { $0.kind == .photo && $0.mask != .cutout }.max { area($0) < area($1) }?.assetID,
                (first.first { $0.textRole == "title" } ?? first.first { $0.assetID?.rawValue == "art-letters" })?.string?.lowercased() ?? "",
                // Where things sit, roughly: two covers with the same bones look like one design in two colours.
                first.filter { ($0.kind == .photo && $0.mask != .cutout) || $0.textRole == "title" }.map { l in
                    let count = Double(document.slideCount)
                    return "\(l.kind.rawValue) " + [l.frame.x * count, l.frame.y, l.frame.width * count, l.frame.height].map { String(Int(($0 * 5).rounded())) }.joined(separator: ",")
                }.sorted().joined(separator: ";"))
    }
}

private extension ClosedRange<Double> {
    func widened(by share: Double) -> ClosedRange<Double> { lowerBound * (1 - share)...upperBound * (1 + share) }
}
