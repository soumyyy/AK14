import Foundation
import Synchronization

/// Looks made of data. `themes.json` holds pages (where photos and words go) and themes (colour, type, photo
/// treatment, mood). Any theme can use any page, so a new look is a few lines of JSON and no code.
public struct ThemeLibrary: Sendable {
    public struct Page: Decodable, Sendable {
        public struct Slot: Decodable, Sendable { let box: [Double]; var mask: Mask?; var cap: Bool? }
        public struct Words: Decodable, Sendable {
            /// "{title}", "{town}", "{date}", "{clock}", "{weekday}", "{range}", "{month}", "{days}", "{count}", "{used}", "{no}".
            let say: String, box: [Double], face: String, size: Double, align: String, colour: String
            /// Set over a photo, so it needs a spot clear of faces. `alt` lists other heights to try.
            var over: Bool?, alt: [Double]?, upper: Bool?, track: Double?
        }
        let slots: [Slot], texts: [Words], span: Int, cover: Bool, closer: Bool

        /// Everything on the page, at a size and place that can be drawn.
        var isSound: Bool {
            func inside(_ b: [Double]) -> Bool {
                b.count == 4 && b.allSatisfy(\.isFinite) && b[2] > 0.01 && b[3] > 0.01 && b[0] >= 0 && b[1] >= 0 && b[0] + b[2] <= Double(span) + 0.001 && b[1] + b[3] <= 1.001
            }
            let filled = (0..<max(1, min(2, span))).allSatisfy { slide in slots.contains { $0.box.count == 4 && $0.box[0] < Double(slide) + 0.9 && $0.box[0] + $0.box[2] > Double(slide) + 0.1 } }
            return (1...2).contains(span) && filled && !(closer && span > 1) && (1...12).contains(slots.count) && texts.count <= 12
                && slots.allSatisfy { inside($0.box) } && texts.allSatisfy { inside($0.box) && $0.size.isFinite && (0...0.4).contains($0.size) && ($0.alt ?? []).allSatisfy { (0...1).contains($0) } }
        }
    }
    public struct Theme: Decodable, Sendable {
        struct Photo: Decodable, Sendable { var saturation: Double?, contrast: Double?, warmth: Double?, filmLook: Double? }
        public let id: String, name: String, blurb: String
        public let tone: CarouselStyle.Tone
        let ground: String, ink: String, accent: String, muted: String
        let fonts: [String: String]
        let cover: String, pages: [String], closer: String
        var photo: Photo?, corner: Double?, `case`: String?, overlay: String?
        let most: Int, suits: Double
        /// How much more it suits a dark set of photos.
        var dark: Double?, grain: Double?
        /// Other colourways and other covers it may open with. One of each is chosen per carousel.
        var colourways: [Colourway]?, covers: [String]?
        struct Colourway: Decodable, Sendable { let ground: String, ink: String, accent: String, muted: String; var overlay: String? }

        func inColours(of c: Colourway?) -> Theme {
            guard let c else { return self }
            return Theme(id: id, name: name, blurb: blurb, tone: tone, ground: c.ground, ink: c.ink, accent: c.accent, muted: c.muted, fonts: fonts, cover: cover, pages: pages,
                         closer: closer, photo: photo, corner: corner, case: `case`, overlay: c.overlay ?? overlay, most: most, suits: suits, dark: dark, grain: grain, colourways: nil, covers: covers)
        }
    }
    /// The file format, not the edition. An app ignores formats it does not know.
    public static let supportedVersions: ClosedRange<Int> = 1...1
    public let version: Int
    let pages: [String: Page]
    public let themes: [Theme]
    /// Counts up with every change to the file, so an app never swaps its own themes for older ones.
    public let edition: Int
    /// Looks to stop offering, coded ones included.
    public let retired: Set<String>
    /// Entries that could not be read, by name.
    public let skipped: [String]

    /// Reads a file one entry at a time: an entry this build cannot read is skipped, and the rest still work.
    public init(data: Data) throws {
        struct Lenient<T: Decodable>: Decodable { let value: T?; init(from d: Decoder) { value = try? T(from: d) } }
        struct Named: Decodable { let id: String? }
        struct File: Decodable { let version: Int; let edition: Int?; let pages: [String: Lenient<Page>]; let themes: [Lenient<Theme>]; let retired: [String]? }
        struct Names: Decodable { let themes: [Lenient<Named>] }
        let file = try JSONDecoder().decode(File.self, from: data), names = (try? JSONDecoder().decode(Names.self, from: data))?.themes.map { $0.value?.id } ?? []
        version = file.version; edition = file.edition ?? 0
        pages = file.pages.compactMapValues(\.value)
        themes = file.themes.compactMap(\.value)
        retired = Set(file.retired ?? [])
        skipped = file.pages.filter { $0.value.value == nil }.map(\.key).sorted()
            + zip(file.themes, names).filter { $0.0.value == nil }.map { $0.1 ?? "unnamed theme" }
    }
    private init(version: Int, edition: Int = 0, pages: [String: Page], themes: [Theme], retired: Set<String>) {
        self.version = version; self.edition = edition; self.pages = pages; self.themes = themes; self.retired = retired; skipped = []
    }

    /// The themes shipped with the app.
    public static let bundled: ThemeLibrary = (try? load()) ?? ThemeLibrary(version: 1, pages: [:], themes: [], retired: [])
    public static func load() throws -> ThemeLibrary {
        guard let url = Bundle.module.url(forResource: "themes", withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
        return try ThemeLibrary(data: Data(contentsOf: url))
    }

    private static let installed = Mutex<ThemeLibrary?>(nil)
    /// The themes in use: a newer file when one has been installed, the bundled ones otherwise.
    public static var current: ThemeLibrary { installed.withLock { $0 } ?? bundled }
    /// Puts a checked library into use. Nil goes back to the bundled one.
    public static func install(_ library: ThemeLibrary?) { installed.withLock { $0 = library } }

    /// This library with every unsound theme and page removed. Nil when the format is unknown or nothing is left.
    public func usable(fontIDs: Set<String>) -> ThemeLibrary? {
        guard Self.supportedVersions.contains(version) else { return nil }
        let sound = pages.filter { $0.value.isSound }
        var seen: Set<String> = []
        let kept = themes.filter { theme in
            ThemeLibrary(version: version, pages: sound, themes: [theme], retired: []).problems(fontIDs: fontIDs).isEmpty && seen.insert(theme.id).inserted
        }
        guard !kept.isEmpty else { return nil }
        return ThemeLibrary(version: version, edition: edition, pages: sound, themes: kept, retired: retired)
    }

    /// What is wrong with the file, in words, or nothing.
    public func problems(fontIDs: Set<String>) -> [String] {
        var out: [String] = []
        for theme in themes {
            for id in [theme.cover, theme.closer] + theme.pages where pages[id] == nil { out.append("\(theme.id): no page \(id)") }
            if pages[theme.cover]?.cover != true { out.append("\(theme.id): \(theme.cover) is not a cover") }
            if pages[theme.closer]?.closer != true && theme.closer != "one-low" { out.append("\(theme.id): \(theme.closer) does not close") }
            for face in ["display", "script", "text", "mono"] {
                let font = theme.fonts[face]?.split(separator: "@").first.map(String.init) ?? ""
                if !fontIDs.contains(font) { out.append("\(theme.id): no font \(font) for \(face)") }
            }
        }
        for theme in themes {
            for id in theme.covers ?? [] where pages[id]?.cover != true { out.append("\(theme.id): \(id) is not a cover") }
            for c in theme.colourways ?? [] { for hex in [c.ink, c.accent, c.muted, c.overlay ?? "#FFFFFF"] where hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) == nil { out.append("\(theme.id): bad colour \(hex)") } }
            if theme.pages.isEmpty || theme.pages.count > 24 { out.append("\(theme.id): needs between 1 and 24 pages") }
            if !(1...40).contains(theme.most) || !theme.suits.isFinite { out.append("\(theme.id): most or suits is out of range") }
            if theme.id.range(of: "^[a-z0-9][a-z0-9-]{0,39}$", options: .regularExpression) == nil { out.append("\(theme.id): bad id") }
            for hex in [theme.ink, theme.accent, theme.muted, theme.overlay ?? "#FFFFFF"] where hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) == nil { out.append("\(theme.id): bad colour \(hex)") }
        }
        for (id, page) in pages where !page.isSound { out.append("\(id): something leaves the page or cannot be drawn") }
        return out
    }

    var styles: [CarouselStyle] {
        themes.map { theme in
            CarouselStyle(id: theme.id, name: theme.name, tone: theme.tone, blurb: theme.blurb, most: theme.most,
                          suits: { theme.suits + (theme.dark ?? 0) * $0.darkness }) { board in lay(theme, on: &board) }
        }
    }

    // MARK: Laying out

    private func lay(_ theme: Theme, on b: inout Board) {
        let colours: [Theme.Colourway?] = [nil] + (theme.colourways ?? []).map { $0 }
        let theme = theme.inColours(of: b.colourway(colours))
        let openers = [theme.cover] + (theme.covers ?? [])
        guard let cover = pages[openers[Int((facts(b).seed >> 24) % UInt64(openers.count))]] ?? pages[theme.cover], b.hasPhotos else { return }
        // The rhythm is the theme's; where it starts is this carousel's own.
        let start = Int((facts(b).seed >> 32) % UInt64(max(1, theme.pages.count)))
        let ground = "ground:\(theme.ground)", facts = b.story.facts
        var recent: [String] = [], shown = 0
        // A cover that needs more photos than there are gives way to one that needs a single one.
        let single = pages.filter { $0.value.cover && $0.value.slots.count == 1 && $0.key == "cover-poster" }.first?.value ?? cover
        put(cover.slots.count <= b.queue.count ? cover : single, theme, ground, facts, &b, isCover: true)
        while b.hasPhotos, b.hasRoom {
            let left = b.queue.count
            if left == 1, let closer = pages[theme.closer] { put(closer, theme, ground, facts, &b, isCover: false); break }
            var best: (id: String, page: Page, cost: Double)?
            for (order, id) in theme.pages.enumerated() {
                guard let page = pages[id], page.slots.count <= left, b.slides + page.span <= Board.maxSlides else { continue }
                // Leave exactly one for the closer, or enough for another page.
                let after = left - page.slots.count
                guard let match = fit(page, b) else { continue }
                var cost = match + (recent.last == id ? 1.2 : recent.contains(id) ? 0.25 : 0) + (after == 0 ? 0.5 : 0)
                // The theme's own order is its rhythm: the page whose turn it is costs least.
                cost += 0.12 * Double((order - (start + shown) % theme.pages.count + theme.pages.count) % theme.pages.count)
                if best == nil || cost < best!.cost { best = (id, page, cost) }
            }
            guard let choice = best else {
                if let closer = pages[theme.closer] { put(closer, theme, ground, facts, &b, isCover: false); continue }
                break
            }
            put(choice.page, theme, ground, facts, &b, isCover: false)
            recent = Array((recent + [choice.id]).suffix(3)); shown += 1
        }
    }

    private func facts(_ b: Board) -> StoryFacts { b.story.facts }

    /// The average cost of putting the next photos into a page's slots, biggest slot first. Nil when a slot runs
    /// across a swipe and no waiting photo can, because half a double page is worse than none.
    private func fit(_ page: Page, _ b: Board) -> Double? {
        var waiting = Array(b.upcoming(page.slots.count + 3)), total = 0.0, worst = 0.0
        if b.story.keepOrder { waiting = Array(b.queue.prefix(page.slots.count)) }
        for slot in order(page.slots) {
            let aspect = slot.box[2] * b.W / (slot.box[3] * b.H), crosses = slot.box[0] < 1 && slot.box[0] + slot.box[2] > 1
            let box = Box(x: Double(b.slides) * b.W + slot.box[0] * b.W, y: 0, w: slot.box[2] * b.W, h: slot.box[3] * b.H)
            let choices = (b.story.keepOrder ? Array(waiting.prefix(1)) : waiting).filter { p in
                !crosses || !b.cutsSomeone(p, CropPlanner.cover(imageAspect: p.aspect, boxAspect: aspect, features: p.features), box)
            }
            // Today before tomorrow, here as in `take`.
            func price(_ p: StylePhoto) -> Double { Board.fitCost(p, aspect) + (p.day != waiting.first?.day ? 0.5 : 0) }
            guard let pick = choices.enumerated().min(by: { price($0.element) < price($1.element) }) else { return nil }
            let cost = price(pick.element)
            total += cost * (0.5 + slot.box[2] * slot.box[3]); worst = max(worst, cost)
            waiting.removeAll { $0.id == pick.element.id }
        }
        // One bad crop spoils a page however well the others sit.
        return total / Double(page.slots.count) * 2 + (worst > 1.4 ? 1.1 : 0)
    }
    private func order(_ slots: [Page.Slot]) -> [Page.Slot] {
        slots.enumerated().sorted { let a = $0.element.box[2] * $0.element.box[3], c = $1.element.box[2] * $1.element.box[3]; return abs(a - c) < 0.01 ? $0.offset < $1.offset : a > c }.map(\.element)
    }

    private func put(_ page: Page, _ theme: Theme, _ ground: String, _ facts: StoryFacts, _ b: inout Board, isCover: Bool) {
        let x = Double(b.slides) * b.W, W = b.W, H = b.H
        for _ in 0..<page.span { b.addSlide(ground, grain: theme.grain ?? 0) }
        let treat = theme.photo.map { PhotoAdjustments(contrast: $0.contrast ?? 0, warmth: $0.warmth ?? 0, saturation: $0.saturation ?? 0, filmLook: $0.filmLook ?? 0) }
        var placed: [(slot: Page.Slot, photo: StylePhoto, box: Box)] = []
        for slot in b.story.keepOrder ? page.slots : order(page.slots) {
            var box = Box(x: x + slot.box[0] * W, y: slot.box[1] * H, w: slot.box[2] * W, h: slot.box[3] * H)
            let board = b, aspect = box.w / box.h
            func safe(_ p: StylePhoto) -> Bool { !board.cutsSomeone(p, CropPlanner.cover(imageAspect: p.aspect, boxAspect: aspect, features: p.features), box) }
            guard let photo = b.take(aspect, ahead: isCover && placed.isEmpty ? 1 : page.slots.count + 2, where: safe) ?? b.take(aspect, ahead: isCover && placed.isEmpty ? 1 : 4) else { break }
            if !safe(photo) {
                // Nobody may be cut by a swipe, so the picture draws back to the slide that holds more of it.
                let slide = ((box.x + box.w / 2 - 1) / W).rounded(.down) * W, lo = max(box.x, slide + 0.06 * W), hi = min(box.x + box.w, slide + 0.94 * W)
                box = Box(x: lo, y: box.y, w: hi - lo, h: box.h)
            }
            // A round window needs a round-ish hole whatever the slide's shape.
            box = b.photo(photo, box, .init(shadow: false, mask: slot.mask, corner: slot.mask == nil && theme.corner != nil && box.w < W * 0.95 ? theme.corner : nil, adjustments: treat))
            placed.append((slot, photo, box))
            if slot.cap == true, box.w > 0.4 * W, let clock = photo.clock ?? facts.day(photo.day)?.short {
                b.line(clock, font: theme.fonts["mono"]!, Box(x: box.x, y: box.y + box.h + 10, w: box.w, h: 34), colour: theme.muted, align: "left", size: 27)
            }
        }
        // The words speak for the largest photo on the page.
        guard let lead = placed.max(by: { $0.box.area < $1.box.area })?.photo else { return }
        for words in page.texts {
            guard let string = say(words.say, lead, facts, b, theme, slide: b.slides - page.span + Int(words.box[0])) else { continue }
            let heights = [words.box[1]] + (words.alt ?? [])
            let boxes = heights.map { Box(x: x + words.box[0] * W, y: $0 * H, w: words.box[2] * W, h: words.box[3] * H) }
            let over = words.over == true
            guard let box = over ? (boxes.first { b.isOpen($0) } ?? boxes.first { b.isClear($0) }) : boxes.first else { continue }
            let large = words.size >= 0.05
            // A photo that kept its shape may not reach this far; then the words are on the page and take its ink.
            let onPhoto = over && placed.contains { $0.box.intersection(box).area > 0.6 * box.area }
            let colour = onPhoto ? (large ? theme.overlay ?? "#FFFFFF" : "#FFFFFF") : words.colour == "accent" ? theme.accent : words.colour == "muted" ? theme.muted : theme.ink
            // Small type is set for a phone, whatever the page asks for.
            b.line(string, font: theme.fonts[words.face] ?? theme.fonts["text"]!, box, colour: colour, align: words.align, size: max(31, words.size * H),
                   tracking: words.track, shadow: onPhoto, role: isCover && words.say.contains("{title}") ? "title" : nil)
        }
    }

    /// Fills a pattern from what is true. A pattern whose facts are missing is left off the page.
    private func say(_ pattern: String, _ p: StylePhoto, _ facts: StoryFacts, _ b: Board, _ theme: Theme, slide: Int) -> String? {
        let day = facts.day(p.day)
        let values: [String: String?] = [
            "title": facts.title, "town": p.town ?? day?.weekday, "date": day?.short, "clock": p.clock, "weekday": day?.weekday ?? p.town,
            "range": facts.range, "month": facts.month, "days": facts.dayCount,
            "count": facts.rollCount > 0 ? "\(facts.rollCount)" : nil, "used": "\(b.story.photos.count)", "no": String(format: "%02d", slide + 1)]
        var out = pattern
        for (key, value) in values where out.contains("{\(key)}") {
            guard let value, !value.isEmpty else {
                // "date, clock" still says something with one half missing.
                out = out.replacingOccurrences(of: ", {\(key)}", with: "").replacingOccurrences(of: "{\(key)}, ", with: "")
                if out.contains("{\(key)}") { return nil }
                continue
            }
            out = out.replacingOccurrences(of: "{\(key)}", with: value)
        }
        return theme.case == "lower" ? out.lowercased() : theme.case == "upper" ? out.uppercased() : out
    }
}
