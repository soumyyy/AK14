import Foundation

// Looks made of type, colour and film.

extension StyleLibrary {
    /// Full-bleed photos with the title standing behind the people in them.
    static let headline = CarouselStyle(id: "headline", name: "Headline",
        blurb: "Big, quiet photos, edge to edge. The title stands behind you, not on top of you.",
        suits: { 0.8 + 0.1 * $0.share(.people) }) { b in
        let W = b.W, H = b.H, facts = b.story.facts, limit = min(12, b.queue.count)
        let words = facts.title.uppercased()
        func spread(_ p: StylePhoto, _ b: inout Board) -> Bool {
            let crop = CropPlanner.cover(imageAspect: p.aspect, boxAspect: 2 * W / H, features: p.features)
            return crop.width * crop.height > 0.72 && !b.cutsSomeone(p, crop, Box(x: 0, y: 0, w: 2 * W, h: H))
        }
        guard let cover = b.take(W / H, ahead: 1) else { return }
        b.addSlide("ground:flat:17171A")
        let full = Box(x: 0, y: 0, w: W, h: H)
        b.photo(cover, full, .init(shadow: false))
        let crop = CropPlanner.cover(imageAspect: cover.aspect, boxAspect: W / H, features: cover.features)
        // Across the shoulders when there is someone to stand in front of it, so the head breaks the line.
        let heads = CropPlanner.facesOnCanvas(cover.features, crop: crop, frame: full)
        let bodies = (cover.features?.humans ?? []).filter { $0.height >= 0.2 }.map { ($0.y - crop.y) / crop.height * H }
        let size = min(330, 1500 / Double(max(4, words.count)) * 1.12)
        let top = heads.map(\.y).min() ?? bodies.min()
        // The foot of the letters ends just inside the hair. If nothing can be lifted out of the photo, the title
        // still stands clear of every face.
        let y = top.map { min(max(90, $0 - size * 0.9), H * 0.62) } ?? H * 0.12
        b.line(words, font: "font-anton", Box(x: 40, y: y, w: W - 80, h: size), colour: "#FFF8EA", size: size, role: "title")
        if top != nil {
            b.photo(cover, full, .init(shadow: false, mask: .cutout))
        }
        if let range = facts.range { b.line(range.uppercased(), font: "font-inter@600", Box(x: 60, y: H - 110, w: W - 120, h: 44), colour: "#FFF8EA", align: "left", size: 30, tracking: 5, shadow: true) }
        b.line("\(facts.days.count > 1 ? "\(facts.days.count) DAYS" : facts.days.first?.weekday.uppercased() ?? "")", font: "font-inter@600", Box(x: 60, y: H - 110, w: W - 120, h: 44), colour: "#FFF8EA", align: "right", size: 30, tracking: 5, shadow: true)
        _ = b.newDay(cover)
        var placed = 1
        while b.hasPhotos, placed < limit, b.hasRoom {
            let x = Double(b.slides) * W
            if placed % 3 == 2, b.slides + 2 <= Board.maxSlides, let i = b.upcoming(6).firstIndex(where: { $0.isWide && spread($0, &b) }) {
                let id = b.queue[i].id, p = b.take(2 * W / H, ahead: 6, where: { $0.id == id })!
                b.addSlide("ground:flat:17171A"); b.addSlide("ground:flat:17171A")
                b.photo(p, Box(x: x, y: 0, w: 2 * W, h: H), .init(shadow: false)); placed += 1
                continue
            }
            guard let p = b.take(W / H, ahead: 5) else { break }
            placed += 1
            if Board.fitCost(p, W / H) > 0.42 {
                // It will not fill a slide without losing someone, so it hangs whole on its own colour.
                b.addSlide("ground:flat:\(PhotoTone.hex(p.features?.color, lightness: 90, chroma: 7).dropFirst())")
                let w = p.isWide ? W - 120 : (H - 300) * p.aspect, h = w / p.aspect
                b.photo(p, Box(x: x + (W - w) / 2, y: (H - h) / 2, w: w, h: h), .init(shadow: false))
            } else {
                b.addSlide("ground:flat:17171A")
                b.photo(p, Box(x: x, y: 0, w: W, h: H), .init(shadow: false))
            }
            if let fact = b.newDay(p) {
                let words = (fact.town.flatMap { $0 == facts.title ? nil : $0 } ?? fact.weekday).uppercased()
                let spots = [Box(x: x + 56, y: H - 250, w: 700, h: 150), Box(x: x + 56, y: 110, w: 700, h: 150)]
                if let spot = spots.first(where: { b.isOpen($0) }) ?? spots.first(where: { b.isClear($0) }) {
                    b.line(words, font: "font-anton", spot, colour: "#FFF8EA", align: "left", size: 130, shadow: true)
                    b.line(fact.short.uppercased(), font: "font-inter@600", Box(x: spot.x + 4, y: spot.y + 156, w: 600, h: 40), colour: "#FFF8EA", align: "left", size: 28, tracking: 5, shadow: true)
                }
            }
        }
    }

    /// A magazine about the trip. Every number in it was counted from the roll.
    static let theIssue = CarouselStyle(id: "the-issue", name: "The Issue",
        blurb: "A travel magazine with a masthead, columns and pull quotes. The facts in it are yours.",
        suits: { 0.72 + ($0.facts.days.count > 1 ? 0.12 : 0) }) { b in
        var voice = StyleVoice(b.story.facts)
        let W = b.W, H = b.H, facts = b.story.facts, ink = "#1D3B34", accent = "#C2502E", ground = "ground:paper:F3ECDD", m = 64.0
        var x = b.addSlide(ground)
        b.line("ISSUE 01", font: "font-inter@600", Box(x: x + m, y: 44, w: 400, h: 30), colour: ink, align: "left", size: 22, tracking: 4)
        b.line((facts.month ?? "").uppercased(), font: "font-inter@600", Box(x: x + W - m - 500, y: 44, w: 500, h: 30), colour: ink, align: "right", size: 22, tracking: 4)
        b.line(facts.title, font: "font-playfairdisplay@900", Box(x: x + m - 10, y: 84, w: W - 2 * m + 20, h: 230), colour: ink, size: 270, role: "title")
        if let p = b.take((W - 2 * m) / (H - 450), ahead: 1) {
            b.photo(p, Box(x: x + m, y: 336, w: W - 2 * m, h: H - 450), .init(shadow: false))
            b.line(facts.towns.count > 1 ? facts.towns.prefix(3).joined(separator: "  ·  ") : facts.days.count > 1 ? "\(facts.days.count) days, \(facts.rollCount) photos" : "the good ones", font: "font-instrumentserif-italic", Box(x: x + m, y: H - 96, w: 700, h: 60), colour: ink, align: "left", size: 46)
            b.art("barcode", Box(x: x + W - m - 190, y: H - 260, w: 190, h: 124), text: facts.days.first.map { $0.date.replacingOccurrences(of: ":", with: "") } ?? "0001", counts: true)
        }
        var page = 2, kind = 0
        while b.hasPhotos, b.hasRoom, b.slides < 16 {
            x = Double(b.slides) * W
            func folio(_ b: inout Board, _ x: Double) {
                b.line(facts.title.uppercased(), font: "font-inter@600", Box(x: x + m, y: 40, w: 500, h: 28), colour: ink, align: "left", size: 20, tracking: 4)
                b.line(String(format: "%02d", page), font: "font-inter@600", Box(x: x + W - m - 120, y: 40, w: 120, h: 28), colour: ink, align: "right", size: 20, tracking: 2)
                b.shape(Box(x: x, y: 82, w: W, h: 3), ink)
                page += 1
            }
            let next = b.queue.first!
            if let fact = b.newDay(next) {
                // A day opens with its own page: name, place, and what the camera counted.
                let day = fact.number; b.addSlide(ground); folio(&b, x)
                let left = page % 2 == 0, photoW = 590.0, col = W - 2 * m - photoW - 44
                let px = left ? x + W - m - photoW : x + m, cx = left ? x + m : x + m + photoW + 44
                let bottom = H - 128, tallH = (bottom - 124) * 0.62
                if let p = b.take(photoW / tallH, ahead: 3) { b.photo(p, Box(x: px, y: 124, w: photoW, h: tallH), .init(shadow: false)) }
                b.line("Day", font: "font-playfairdisplay@800", Box(x: cx, y: 128, w: col, h: 70), colour: ink, align: "left", size: 72)
                b.line(["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"].indices.contains(day - 1) ? ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"][day - 1] : "\(day)", font: "font-playfairdisplay@800", Box(x: cx, y: 206, w: col, h: 76), colour: ink, align: "left", size: 78)
                b.line(fact.town ?? fact.weekday, font: "font-instrumentserif-italic", Box(x: cx, y: 300, w: col, h: 64), colour: accent, align: "left", size: 58)
                var facts2 = ["\(fact.weekday), \(fact.short).", "\(fact.photoCount) photos."]
                if let a = StoryFacts.clock(fact.first), let z = StoryFacts.clock(fact.last), a != z { facts2.append("First one at \(a), last at \(z).") }
                b.text(facts2.joined(separator: " "), font: "font-instrumentserif", Box(x: cx, y: 392, w: col, h: 380), size: 37, colour: "#2C2C2A", leading: 9)
                let smallH = bottom - 124 - tallH - 44, sy = 124 + tallH + 44
                if let q = b.take(590 / smallH, ahead: 4, max: 1.2) {
                    b.photo(q, Box(x: left ? x + m : x + W - m - 590, y: sy, w: 590, h: smallH), .init(shadow: false))
                    if let quote = voice.note(q) {
                        b.text("“\(quote)”", font: "font-instrumentserif-italic", Box(x: left ? x + m + 634 : x + m, y: sy + 4, w: 318, h: smallH - 70), size: 56, colour: ink, leading: 4)
                    }
                    if let clock = q.clock { b.line(clock, font: "font-inter@500", Box(x: left ? x + m + 636 : x + m + 2, y: bottom - 34, w: 300, h: 30), colour: accent, align: "left", size: 23, tracking: 2) }
                }
                continue
            }
            kind += 1
            if kind % 3 == 1, b.slides + 2 <= Board.maxSlides {
                // A picture that runs over the fold.
                let box = Box(x: x + 300, y: 124, w: 2 * W - 300 - m, h: H * 0.6)
                let board = b
                if let p = b.take(box.w / box.h, ahead: 7, max: 0.3, where: { q in
                    q.isWide && !board.cutsSomeone(q, CropPlanner.cover(imageAspect: q.aspect, boxAspect: box.w / box.h, features: q.features), box) }) {
                    b.addSlide(ground); folio(&b, x); b.addSlide(ground); folio(&b, x + W)
                    b.photo(p, box, .init(shadow: false))
                    b.text(voice.note(p).map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? p.town ?? "", font: "font-playfairdisplay@800", Box(x: x + m, y: 130, w: 215, h: H * 0.55), size: 50, colour: ink, leading: 4)
                    let low = 124 + H * 0.6 + 40, lowH = H - 90 - low
                    var cursor = x + 300
                    for width in [430.0, 560, 430] {
                        guard let q = b.take(width / lowH, ahead: 4, max: 0.9) else { break }
                        var bx = Box(x: cursor, y: low, w: width, h: lowH)
                        let crop = CropPlanner.cover(imageAspect: q.aspect, boxAspect: width / lowH, features: q.features)
                        if b.cutsSomeone(q, crop, bx) { bx.x = (bx.x + width / 2 < x + W) ? x + W - width - 30 : x + W + 30 }
                        b.photo(q, bx, .init(shadow: false)); cursor = bx.x + width + 36
                    }
                    continue
                }
            }
            b.addSlide(ground)
            if kind % 3 == 2, let p = b.take(W / H, ahead: 4, max: 0.35) {
                b.photo(p, Box(x: x, y: 0, w: W, h: H), .init(shadow: false)); page += 1
                let spot = Box(x: x + m, y: H - 130, w: 700, h: 60)
                if let town = p.town ?? p.clock, b.isOpen(spot) { b.line([town, p.town == nil ? nil : p.clock].compactMap { $0 }.joined(separator: ", "), font: "font-instrumentserif-italic", spot, colour: "#FFFFFF", align: "left", size: 46, shadow: true) }
                continue
            }
            folio(&b, x)
            let hTop = (H - 250) * 0.56, hLow = H - 250 - hTop - 36
            if let p = b.take((W - 2 * m) / hTop, ahead: 5) { b.photo(p, Box(x: x + m, y: 124, w: W - 2 * m, h: hTop), .init(shadow: false)) }
            let half = (W - 2 * m - 36) / 2
            for i in 0..<2 { if let q = b.take(half / hLow, ahead: 4) { b.photo(q, Box(x: x + m + Double(i) * (half + 36), y: 124 + hTop + 36, w: half, h: hLow), .init(shadow: false)) } }
            b.line([next.town, facts.day(next.day)?.short].compactMap { $0 }.joined(separator: ", "), font: "font-instrumentserif-italic", Box(x: x + m, y: H - 80, w: 700, h: 44), colour: ink, align: "left", size: 34)
        }
    }

    /// Tight tiles, one fat word, small talk.
    static let dumpGrid = CarouselStyle(id: "dump-grid", name: "Dump Grid",
        blurb: "Everything at once: tight tiles, one fat word, captions in pills and stickers on the joins.",
        suits: { 0.66 + 0.24 * min(1, Double($0.photos.count) / 24) }) { b in
        var voice = StyleVoice(b.story.facts)
        let W = b.W, H = b.H, facts = b.story.facts, gap = 14.0, orange = "#F2542D", ground = "ground:flat:FFFFFF"
        let half = (W - 3 * gap) / 2, rowH = (H - 3 * gap) / 2
        // Half a gap at each edge would double at a cut, so the grid is measured to run on evenly.
        func cell(_ x: Double, _ col: Int, _ row: Int, _ cols: Int = 1, _ rows: Int = 1) -> Box {
            Box(x: x + gap + Double(col) * (half + gap), y: gap + Double(row) * (rowH + gap), w: Double(cols) * half + Double(cols - 1) * gap, h: Double(rows) * rowH + Double(rows - 1) * gap)
        }
        var x = b.addSlide(ground)
        if let p = b.take(cell(x, 0, 0, 2).w / rowH, ahead: 1) { b.photo(p, cell(x, 0, 0, 2), .init(shadow: false)) }
        let tile = cell(x, 0, 1)
        b.shape(tile, orange)
        let words = facts.title.uppercased().split(separator: " ").prefix(2).map(String.init), rows = words.count == 1 ? [words[0], "DUMP"] : words
        for (i, w) in rows.enumerated() { b.line(w, font: "font-delagothicone", Box(x: tile.x + 34, y: tile.y + 60 + Double(i) * 128, w: tile.w - 68, h: 120), colour: "#FFF6E5", align: "left", size: 122, role: i == 0 ? "title" : nil) }
        b.line(facts.shortMonth?.lowercased() ?? "", font: "font-delagothicone", Box(x: tile.x + 36, y: tile.y + 340, w: 300, h: 50), colour: "#FFD9A8", align: "left", size: 44)
        if let p = b.take(half / rowH, ahead: 4) { b.photo(p, cell(x, 1, 1), .init(shadow: false)) }
        b.pin("smiley", w: 170, h: 170, at: [(tile.x + tile.w - 20, tile.y + tile.h - 110), (tile.x + tile.w - 110, tile.y + tile.h - 100)], rotation: 12)
        var n = 0
        while b.hasPhotos, b.hasRoom, b.slides < 12 {
            x = b.addSlide(ground); n += 1
            var boxes: [Box]
            switch b.queue.count < 3 ? 3 : n % 4 {
            case 1: boxes = [cell(x, 0, 0), cell(x, 1, 0), cell(x, 0, 1), cell(x, 1, 1)]
            case 2: boxes = [cell(x, 0, 0, 1, 2), cell(x, 1, 0), cell(x, 1, 1)]
            case 3: boxes = b.queue.count == 1 ? [cell(x, 0, 0, 2, 2)] : [cell(x, 0, 0, 2), cell(x, 0, 1, b.queue.count == 2 ? 2 : 1)] + (b.queue.count == 2 ? [] : [cell(x, 1, 1)])
            default: boxes = [cell(x, 0, 0), cell(x, 0, 1), cell(x, 1, 0, 1, 2)]
            }
            var last: StylePhoto?, here: [StylePhoto?] = []
            for box in boxes { if let p = b.take(box.w / box.h, ahead: 5) { b.photo(p, box, .init(shadow: false)); last = p; here.append(p) } }
            if let last, let note = voice.note(last) {
                let w = Board.width(note, 32) + 66
                let spots = [(x + W / 2 - w / 2, H / 2 - 34), (x + 50, H - 130), (x + W - w - 50, H - 130), (x + 50, H / 2 - 120), (x + W - w - 50, 60)]
                if let (px, py) = spots.first(where: { b.isClear(Box(x: $0.0, y: $0.1, w: w, h: 68)) }) { b.bubble(note, x: px, y: py, height: 68) }
            }
            let sticker = b.pick(["daisy", "cherry", "sun", "bolt", "butterfly", "leaf", "cloud"]), size = b.rng.range(150, 200)
            b.pin(sticker, w: size, h: size, at: [(x, H / 2), (x, H * 0.25), (x, H * 0.8), (x + 130, H - 140), (x + W / 2, H / 2 + 130)], rotation: b.tilt(16))
            if n % 2 == 0, let p = b.person(avoiding: here, turn: n) {
                b.cutout(p, height: 440, at: [(x + W / 2, H - 230), (x + W - 170, H - 230), (x + 180, H - 230)], rotation: b.tilt(5))
            }
        }
    }

    /// Negatives across the light table, the keepers printed big and circled.
    static let contactSheet = CarouselStyle(id: "contact-sheet", name: "Contact Sheet",
        blurb: "A light table. Film runs through every slide, and the keepers are circled in red.",
        suits: { 0.7 + 0.12 * min(1, Double($0.photos.count) / 20) }) { b in
        let W = b.W, H = b.H, facts = b.story.facts, black = "ground:flat:111112", cream = "#F1EADB", red = "#E23D28", amber = "#F0A23A"
        let stripH = 470.0, frameW = 510.0, frameH = 344.0
        let keepers = max(1, min(15, b.queue.count / 3))
        var voice = StyleVoice(facts)
        // One keeper to a slide, two frames of film. The strip runs under all of them.
        for _ in 0..<keepers { b.addSlide(black) }
        let end = Double(keepers) * W
        var frame = Int(b.rng.range(2, 9))
        func stripY(_ slide: Int) -> Double { H - stripH - 46 }
        b.shape(Box(x: 0, y: stripY(0), w: end, h: stripH), "#1E1B19")
        b.art("sprockets", Box(x: 0, y: stripY(0) + 6, w: end, h: 40), tint: cream); b.art("sprockets", Box(x: 0, y: stripY(0) + stripH - 46, w: end, h: 40), tint: cream)
        for slide in 0..<keepers {
            let x = Double(slide) * W, top = stripY(slide)
            guard let hero = b.take(0.86, ahead: slide == 0 ? 1 : 3) else { continue }
            let boxH = top - 150, wide = hero.isWide, h = wide ? min(boxH, 880 / 1.33) : boxH, w = wide ? h * 1.33 : min(h * 0.8, 820)
            let heroBox = Box(x: x + (slide == 0 ? W - w - 90 : slide % 2 == 0 ? 100 : W - w - 100), y: 84 + (boxH - h) / 2, w: w, h: h)
            b.photo(hero, heroBox, .init(rotation: b.tilt(1.8), border: 0.016))
            let side = heroBox.x - x > W / 2 - w / 2 + 1 ? x + 46 : heroBox.x + w + 40, sideW = max(120, W - w - 190)
            let text = Box(x: side, y: 96, w: sideW, h: 60)
            if slide == 0 {
                b.line(facts.title.uppercased(), font: "font-anton", Box(x: x + 50, y: 0.5 * (H - stripH) - 90, w: H - stripH - 180, h: 180).turned, colour: cream, size: 180, rotation: -90, role: "title")
            } else {
                b.line(facts.day(hero.day)?.short.uppercased() ?? "", font: "font-jetbrainsmono@600", text, colour: amber, align: "left", size: 28)
                b.line(hero.clock ?? "", font: "font-jetbrainsmono@600", Box(x: side, y: 140, w: sideW, h: 50), colour: cream, align: "left", size: 28)
            }
            for i in 0..<2 {
                let fx = x + 15 + Double(i) * 540, fy = top + 63
                if let p = b.take(frameW / frameH, ahead: 6) { b.photo(p, Box(x: fx, y: fy, w: frameW, h: frameH), .init(shadow: false)) }
                else { b.shape(Box(x: fx, y: fy, w: frameW, h: frameH), "#2A2624") }
                b.line("\(frame)\(i == 0 ? "" : "A")", font: "font-jetbrainsmono@700", Box(x: fx + 6, y: top + 48, w: 90, h: 14), colour: amber, align: "left", size: 17)
                if i == 1 { frame += 1 }
            }
            if slide > 0, slide % 2 == 0, let note = voice.note(hero) {
                // What someone would write on the print with the same red pencil.
                b.line(note, font: "font-permanentmarker", Box(x: side - 10, y: top / 2 - 30, w: sideW + 20, h: 60), colour: red, size: 44, rotation: -6)
            }
            let mark = slide % 3
            if mark == 0 { b.art("ring", Box(x: x + (slide % 2 == 0 ? 0 : 540) - 6, y: top + 34, w: 552, h: 402), rotation: b.tilt(2), tint: red) }
            else if mark == 1 { b.pin("star", w: 150, h: 150, at: [(side + sideW / 2, top - 150), (side + sideW / 2, 320)], rotation: b.tilt(10), tint: red) }
            else { b.pin("heart", w: 140, h: 130, at: [(side + sideW / 2, top - 150), (side + sideW / 2, 320)], rotation: b.tilt(10), tint: red) }
        }
    }

    /// Every slide takes its colour from the photo on it.
    static let colourStory = CarouselStyle(id: "colour-story", name: "Colour Story",
        blurb: "Each slide is painted from its own photo, with arches, circles and prints that step over the colour change.",
        suits: { 0.7 + 0.2 * min(1, Double(Set($0.photos.compactMap { p in p.features?.color.map { c in Int(atan2(c.b, c.a) * 2) } }).count) / 5) }) { b in
        let W = b.W, H = b.H, facts = b.story.facts
        func ground(_ p: StylePhoto?, _ turn: Int) -> (String, String, String) {
            let c = p?.features?.color, light = turn % 3 != 1
            // Two pale slides, then a deep one, so neighbours never blend.
            return light ? ("ground:flat:\(PhotoTone.hex(c, lightness: turn % 3 == 0 ? 86 : 79, chroma: turn % 3 == 0 ? 20 : 30).dropFirst())", PhotoTone.hex(c, lightness: 24, chroma: 26), PhotoTone.hex(c, lightness: 52, chroma: 48))
                : ("ground:flat:\(PhotoTone.hex(c, lightness: 27, chroma: 27).dropFirst())", PhotoTone.hex(c, lightness: 92, chroma: 12), PhotoTone.hex(c, lightness: 70, chroma: 45))
        }
        var turn = 0, x = 0.0
        if let p = b.take(0.8, ahead: 1) {
            let (g, ink, accent) = ground(p, 0); b.addSlide(g)
            let w = 760.0, h = min(w / 0.74, H - 380)
            b.photo(p, Box(x: (W - w) / 2, y: 90, w: w, h: h), .init(shadow: false, mask: .arch))
            b.line(facts.title, font: "font-dmserifdisplay", Box(x: 50, y: H - 275, w: W - 100, h: 190), colour: ink, size: 230, role: "title")
            b.line(facts.month ?? facts.range ?? "", font: "font-outfit@500", Box(x: 100, y: H - 82, w: W - 200, h: 40), colour: accent, size: 30, tracking: 2)
        }
        while b.hasPhotos, b.hasRoom, b.slides < 14 {
            turn += 1; x = Double(b.slides) * W
            let lead = b.queue.first!, (g, ink, accent) = ground(lead, turn)
            b.addSlide(g)
            let colours = [accent, ink, PhotoTone.hex(lead.features?.color, lightness: 62, chroma: 34)].joined(separator: "|")
            switch turn % 4 {
            case 1: // One tall photo, a circle that rolls on to the next slide.
                if let p = b.take(0.78, ahead: 1) { b.photo(p, Box(x: x + 80, y: 90, w: 700, h: min(700 / 0.74, H - 380)), .init(shadow: false, corner: 0.05)) }
                if b.queue.count > 1, b.hasRoom, let q = b.take(1, ahead: 5, max: 0.9) { b.photo(q, Box(x: x + 640, y: H - 520, w: 410, h: 410), .init(border: 0, shadow: false, mask: .circle)) }
                b.line(facts.day(lead.day)?.weekday ?? "", font: "font-dmserifdisplay", Box(x: x + 80, y: H - 220, w: 520, h: 110), colour: ink, align: "left", size: 96)
                b.line([lead.town, lead.clock].compactMap { $0 }.joined(separator: ", "), font: "font-outfit@500", Box(x: x + 84, y: H - 112, w: 520, h: 38), colour: accent, align: "left", size: 28)
            case 2: // Two arches, stepping.
                for i in 0..<2 { if let p = b.take(0.66, ahead: 4) { b.photo(p, Box(x: x + 70 + Double(i) * 480, y: i == 0 ? 90 : 300, w: 460, h: H - 480), .init(shadow: false, mask: i == 0 ? .arch : nil, corner: i == 0 ? nil : 0.05)) } }
                b.art("swatches", Box(x: x + 76, y: H - 260, w: 290, h: 116), text: colours)
            case 3: // Whole and wide, with air.
                if let p = b.take(1.33, ahead: 5) {
                    let w = p.isWide ? W - 120 : 720, h = p.isWide ? w / 1.33 : w / 0.8
                    b.photo(p, Box(x: x + (W - w) / 2, y: (H - h) / 2 - 60, w: w, h: h), .init(shadow: false, corner: 0.04))
                    b.line([p.town, facts.day(p.day)?.short].compactMap { $0 }.joined(separator: ", "), font: "font-dmserifdisplay", Box(x: x + 80, y: (H + h) / 2 - 20, w: W - 160, h: 90), colour: ink, size: 62)
                }
            default:
                if let p = b.take(W / H, ahead: 3) { b.photo(p, Box(x: x + 60, y: 60, w: W - 120, h: H - 120), .init(shadow: false, mask: .arch)) }
            }
        }
    }

    /// Faces only, four to a strip, straight out of the booth.
    static let photobooth = CarouselStyle(id: "photobooth", name: "Photobooth",
        blurb: "Booth strips made from everyone’s faces, in black and white and faded colour.",
        suits: { $0.portraits.count < 6 ? 0 : 0.5 + 0.4 * min(1, Double($0.portraits.count) / 14) }) { b in
        let W = b.W, H = b.H, facts = b.story.facts, portraits = b.story.portraits
        let checks = [("ground:gingham:DB5461", "#C7372F"), ("ground:gingham:3E6FA3", "#27477A")]
        // Every face big enough to print, each used once, the strongest photos first.
        var shots: [(StylePhoto, UnitRect)] = []
        for p in portraits { for f in p.faces where f.box.height * Double(p.pixelHeight) >= 170 { shots.append((p, f.box)) } }
        shots = Array(shots.prefix(54))
        guard shots.count >= 4 else { return }
        // Six frames on the cover and twelve on each slide after it. Nobody sits twice.
        let slides = max(2, min(8, 1 + Int((Double(max(0, shots.count - 6)) / 12).rounded())))
        for _ in 0..<slides { b.addSlide(checks[0].0) }
        for y in [0, H - 70] { b.art("checker", Box(x: 0, y: y, w: Double(slides) * W, h: 70), tint: "#17171A") }
        var next = 0
        func strip(_ b: inout Board, x: Double, y: Double, frames: Int, w: Double, angle: Double, mono: Bool, warm: Bool) {
            let pad = w * 0.07, fh = (w - 2 * pad) * 0.82, h = Double(frames) * (fh + pad) + pad + w * 0.2
            // The strip is one sheet; the frames turn with it.
            b.art("sheet", Box(x: x, y: y, w: w, h: h), rotation: angle, tint: mono ? "#FBFAF6" : "#1B1A1C")
            let cx = x + w / 2, cy = y + h / 2, r = angle * .pi / 180
            func turned(_ bx: Box) -> Box {
                let dx = bx.x + bx.w / 2 - cx, dy = bx.y + bx.h / 2 - cy
                return Box(x: cx + dx * cos(r) - dy * sin(r) - bx.w / 2, y: cy + dx * sin(r) + dy * cos(r) - bx.h / 2, w: bx.w, h: bx.h)
            }
            for i in 0..<frames {
                let (p, face) = shots[next % shots.count]; next += 1
                let box = turned(Box(x: x + pad, y: y + pad + Double(i) * (fh + pad), w: w - 2 * pad, h: fh))
                // Head and shoulders: the face a little above the middle.
                let ch = min(1, face.height * 2.35), cw = min(1, ch / p.aspect * (box.w / box.h)), useH = cw * p.aspect / (box.w / box.h)
                let crop = UnitRect(x: min(max(0, face.x + face.width / 2 - cw / 2), 1 - cw), y: min(max(0, face.y + face.height * 0.52 - useH * 0.46), 1 - useH), width: cw, height: useH)
                b.addCrop(p, crop, box, rotation: angle, adjustments: mono ? PhotoAdjustments(saturation: -1, filmLook: 0.4) : PhotoAdjustments(warmth: warm ? 0.5 : -0.4, saturation: -0.1, filmLook: 0.8))
            }
            let foot = turned(Box(x: x + pad, y: y + h - w * 0.2, w: w - 2 * pad, h: w * 0.15))
            b.line(facts.day((shots[(next - 1) % shots.count]).0.day)?.short.lowercased() ?? facts.title.lowercased(), font: "font-caveatbrush", foot, colour: mono ? "#17171A" : "#F6E7C8", size: w * 0.13, rotation: angle)
        }
        // Cover: the title on a label between two strips.
        strip(&b, x: 70, y: 380, frames: 3, w: 350, angle: -5, mono: true, warm: false)
        strip(&b, x: 640, y: 330, frames: 3, w: 370, angle: 4, mono: false, warm: true)
        b.line(facts.title.uppercased(), font: "font-delagothicone", Box(x: 60, y: 118, w: W - 120, h: 170), colour: "#17171A", size: 170, fill: nil, role: "title")
        b.pin("heart", w: 150, h: 140, at: [(530, 480), (530, 900)], rotation: -10, tint: "#C7372F")
        for slide in 1..<slides {
            let x = Double(slide) * W, dark = slide % 2 == 0, left = shots.count - next
            b.setGround(checks[slide % 2].0, slide: slide)
            if left >= 11 {
                strip(&b, x: x + 56, y: dark ? 130 : 190, frames: 4, w: 300, angle: dark ? -3 : 3, mono: dark, warm: true)
                strip(&b, x: x + 392, y: dark ? 210 : 120, frames: 4, w: 300, angle: dark ? 2 : -3, mono: !dark, warm: false)
                strip(&b, x: x + 728, y: dark ? 140 : 200, frames: 4, w: 300, angle: dark ? -2 : 4, mono: dark, warm: true)
            } else {
                // The last few print bigger, two strips to the slide.
                let frames = max(1, min(3, left / 2))
                let top = (H - Double(frames) * 330 - 60) / 2
                strip(&b, x: x + 100, y: top, frames: frames, w: 400, angle: -3, mono: dark, warm: true)
                strip(&b, x: x + 580, y: top + 40, frames: frames, w: 400, angle: 3, mono: !dark, warm: false)
            }
            b.pin(b.pick(["smiley", "cherry", "bolt", "daisy"]), w: 170, h: 170, at: [(x, H - 200), (x, 170), (x + 375, H - 130), (x + 710, H - 130)], rotation: b.tilt(14))
        }
    }

    /// The camcorder's own overlay on full-bleed frames.
    static let camcorder = CarouselStyle(id: "camcorder", name: "Camcorder",
        blurb: "Full frames through an old viewfinder, stamped with the time each one was taken.",
        suits: { 0.6 + 0.35 * min(1, $0.darkness * 1.1) }) { b in
        let W = b.W, H = b.H, facts = b.story.facts, white = "#FFFFFF", limit = min(12, b.queue.count)
        var n = 0
        while b.hasPhotos, b.hasRoom, n < limit {
            guard let p = b.take(W / H, ahead: n == 0 ? 1 : 5) else { break }
            let x = b.addSlide("ground:flat:0B0B0C", grain: 0.05), fits = Board.fitCost(p, W / H) < 0.42
            let soft = PhotoAdjustments(warmth: 0.2, saturation: -0.05, filmLook: 0.9)
            if fits { b.photo(p, Box(x: x, y: 0, w: W, h: H), .init(shadow: false, adjustments: soft)) }
            else { let h = W / max(1, p.aspect); b.photo(p, Box(x: x, y: (H - h) / 2, w: W, h: h), .init(shadow: false, adjustments: soft)) }
            b.art("viewfinder", Box(x: x + 64, y: 64, w: W - 128, h: H - 128))
            b.shape(Box(x: x + 104, y: 113, w: 26, h: 26), "#F0322B", kind: "roundedRect")
            b.line("REC", font: "font-jetbrainsmono@700", Box(x: x + 142, y: 100, w: 140, h: 52), colour: white, align: "left", size: 40, shadow: true)
            b.line(String(format: "%02d/%02d", n + 1, limit), font: "font-jetbrainsmono@700", Box(x: x + W - 340, y: 100, w: 236, h: 52), colour: white, align: "right", size: 36, shadow: true)
            let date = p.local.map { StoryFacts.format($0, "dd.MM.yyyy") } ?? "", clock = p.local.map { StoryFacts.format($0, "HH:mm") } ?? ""
            b.line(date, font: "DSEG7Classic-Bold", Box(x: x + W - 484, y: H - 190, w: 380, h: 40), colour: "#FFB23E", align: "right", size: 38, shadow: true)
            b.line(clock, font: "DSEG7Classic-Bold", Box(x: x + W - 484, y: H - 136, w: 380, h: 40), colour: "#FFB23E", align: "right", size: 38, shadow: true)
            if n == 0 {
                let size = 230.0, spots = [180.0, H - 470, H * 0.42].map { Box(x: x + 100, y: $0, w: W - 200, h: size) }
                b.line(facts.title.uppercased(), font: "font-dotgothic16", spots.first { b.isOpen($0) } ?? spots[0], colour: white, align: "left", size: size * 0.9, shadow: true, role: "title")
            } else if let town = p.town {
                b.line(town.uppercased(), font: "font-jetbrainsmono@700", Box(x: x + 104, y: H - 144, w: 420, h: 50), colour: white, align: "left", size: 34, shadow: true)
            }
            n += 1
        }
    }

    /// White wall, thin frames, museum labels.
    static let galleryWall = CarouselStyle(id: "gallery-wall", name: "Gallery Wall",
        blurb: "Prints hung on a white wall with small labels. The quiet one.", suits: { _ in 0.68 }) { b in
        let W = b.W, H = b.H, facts = b.story.facts, ink = "#26241F", quiet = "#8A857B", ground = "ground:flat:F7F5F1"
        func plate(_ b: inout Board, _ p: StylePhoto, _ x: Double, _ y: Double, _ w: Double) {
            b.line(p.town ?? facts.day(p.day)?.weekday ?? facts.title, font: "font-instrumentserif", Box(x: x, y: y, w: w, h: 40), colour: ink, align: "left", size: 34)
            b.line([facts.day(p.day)?.short, p.clock].compactMap { $0 }.joined(separator: ", "), font: "font-inter@400", Box(x: x, y: y + 42, w: w, h: 28), colour: quiet, align: "left", size: 21)
        }
        /// Hangs a photo whole, inside a mat, no larger than the space given.
        func hang(_ b: inout Board, _ p: StylePhoto, centreX: Double, centreY: Double, maxW: Double, maxH: Double, label: Bool = true) {
            let a = min(1.5, max(0.72, p.aspect)), w = min(maxW, maxH * a), h = w / a, box = Box(x: centreX - w / 2, y: centreY - h / 2, w: w, h: h)
            b.shape(Box(x: box.x - 30, y: box.y - 30, w: w + 60, h: h + 60), "#FFFFFF"); b.layers[b.layers.count - 1].shadow = true
            b.photo(p, box, .init(shadow: false))
            if label { plate(&b, p, box.x - 28, box.y + h + 56, max(300, w)) }
        }
        var x = b.addSlide(ground)
        if let p = b.take(0.8, ahead: 1) { hang(&b, p, centreX: x + W / 2, centreY: H * 0.43, maxW: 760, maxH: H * 0.64, label: false) }
        b.line(facts.title, font: "font-instrumentserif", Box(x: x + 80, y: H - 260, w: W - 160, h: 130), colour: ink, size: 128, role: "title")
        b.line([facts.range, facts.rollCount > 0 ? "\(b.story.photos.count) of \(facts.rollCount)" : nil].compactMap { $0 }.joined(separator: "   "), font: "font-inter@400", Box(x: x + 80, y: H - 112, w: W - 160, h: 34), colour: quiet, size: 25)
        var turn = 0
        while b.hasPhotos, b.hasRoom, b.slides < 14 {
            turn += 1; x = Double(b.slides) * W
            if turn % 3 == 0, b.slides + 2 <= Board.maxSlides {
                let w = 1500.0, h = w / 1.5, box = Box(x: x + W - w / 2, y: (H - h) / 2 - 40, w: w, h: h)
                let board = b
                if let p = b.take(1.5, ahead: 7, max: 0.25, where: { q in q.isWide && !board.cutsSomeone(q, CropPlanner.cover(imageAspect: q.aspect, boxAspect: 1.5, features: q.features), box) }) {
                    b.addSlide(ground); b.addSlide(ground)
                    b.shape(Box(x: box.x - 30, y: box.y - 30, w: w + 60, h: h + 60), "#FFFFFF"); b.layers[b.layers.count - 1].shadow = true
                    b.photo(p, box, .init(shadow: false)); plate(&b, p, box.x - 28, box.y + h + 56, 500)
                    continue
                }
            }
            b.addSlide(ground)
            if turn % 3 == 1, b.queue.count > 1, let p = b.take(0.8, ahead: 3), let q = b.take(1.0, ahead: 4) {
                let flip = turn % 2 == 0
                hang(&b, p, centreX: x + (flip ? W - 360 : 360), centreY: H * 0.31, maxW: 540, maxH: H * 0.45)
                hang(&b, q, centreX: x + (flip ? 300 : W - 300), centreY: H * 0.785, maxW: 420, maxH: H * 0.24)
            } else if turn % 3 == 2, b.queue.count > 2, let p = b.take(0.72, ahead: 3) {
                // Three to a wall: a tall one beside two stacked.
                hang(&b, p, centreX: x + 330, centreY: H * 0.42, maxW: 470, maxH: H * 0.62)
                for i in 0..<2 { if let q = b.take(0.9, ahead: 4) { hang(&b, q, centreX: x + 815, centreY: H * (i == 0 ? 0.27 : 0.67), maxW: 330, maxH: H * 0.27) } }
            } else if let p = b.take(0.8, ahead: 3) { hang(&b, p, centreX: x + W / 2, centreY: H * 0.46, maxW: 860, maxH: H * 0.7) }
        }
    }
}

private extension Box {
    /// The box a line needs when it is turned a quarter: same centre once rotated.
    var turned: Box { Box(x: x + h / 2 - w / 2, y: y + 0, w: w, h: h) }
}

extension Board {
    /// A photo with a crop chosen by the style.
    mutating func addCrop(_ p: StylePhoto, _ crop: UnitRect, _ box: Box, rotation: Double, adjustments: PhotoAdjustments?) {
        photo(p, box, PhotoLook(rotation: rotation, shadow: false, adjustments: adjustments))
        layers[layers.count - 1].crop = crop
    }
}
