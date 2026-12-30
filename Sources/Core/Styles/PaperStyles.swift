import Foundation

// Looks made of paper: prints, tape, notes, stamps.

extension StyleLibrary {
    /// Photos run edge to edge along the whole strip, with prints taped over the joins and a title cut from magazines.
    static let cutAndPaste = CarouselStyle(id: "cut-and-paste", name: "Cut & Paste", tone: .playful,
        blurb: "One long collage. Photos run through every swipe, with taped prints, cut-out letters and your own people as stickers.", least: 3, most: 19,
        suits: { 0.7 + 0.3 * min(1, $0.share(.place) * 2.5) }) { b in
        var voice = StyleVoice(b.story.facts)
        let H = b.H, W = b.W, facts = b.story.facts
        // Every third photo or so becomes a print; the rest run full height.
        let count = b.queue.count
        let slides = max(2, min(b.story.isExact ? 20 : 9, Int((Double(count) / 1.9).rounded())))
        for _ in 0..<slides { b.addSlide("ground:flat:17171A") }
        let end = Double(slides) * W
        var x = 0.0, joins: [Double] = [], bases: [(StylePhoto, Box)] = []
        while x < end - 1 {
            // The widest photo that can run from here without a cut passing through someone.
            let left = end - x
            var choice: (Int, Double, Double)?
            for (i, p) in b.upcoming(6).enumerated() where !(x == 0 && i > 0) {
                for width in [1.5, 1.25, 1.0, 0.75, 0.62] {
                    var w = min(width * W, left)
                    if left - w < 0.5 * W { w = left }
                    if w > 1.75 * W { continue }
                    let box = Box(x: x, y: 0, w: w, h: H), cost = Board.fitCost(p, w / H)
                    let crop = CropPlanner.cover(imageAspect: p.aspect, boxAspect: w / H, features: p.features)
                    if b.cutsSomeone(p, crop, box) { continue }
                    let seam = ((x + w) / W).rounded() * W, onCut = abs(seam - (x + w)) < 60 && seam < end - 1
                    let c = cost + 0.09 * Double(i) + (onCut ? 0.3 : 0) + (p.kind == .place ? 0 : 0.08) + (w < 0.7 * W ? 0.15 : 0)
                    if choice == nil || c < choice!.2 { choice = (i, w, c) }
                }
            }
            guard let (index, w, _) = choice else {
                guard let p = b.queue.first else { break }
                // Nothing in reach may cross the cut, so this one stops at it.
                let stop = min(end, ((x / W).rounded(.down) + 1) * W)
                _ = b.take((stop - x) / H, ahead: 1)
                b.photo(p, Box(x: x, y: 0, w: stop - x, h: H), .init(shadow: false)); bases.append((p, Box(x: x, y: 0, w: stop - x, h: H)))
                x = stop; joins.append(x); continue
            }
            let wanted = b.queue[index].id
            guard let p = b.take(w / H, ahead: 6, where: { $0.id == wanted }) else { break }
            let box = Box(x: x, y: 0, w: w, h: H)
            b.photo(p, box, .init(shadow: false)); bases.append((p, box))
            x += w; joins.append(x)
        }
        // The title goes where the first photo leaves room for it.
        let words = b.story.facts.title, title = (words.count <= 11 ? words[...] : words.split(separator: " ").first ?? "").prefix(11)
        let letterH = min(210, 900 / Double(max(4, title.count)) * 1.25)
        let titleSpots = [70.0, 130, H - letterH - 90, H - letterH - 160]
        let titleBox = titleSpots.map { Box(x: 60, y: $0, w: 960, h: letterH) }.first { b.isClear($0) } ?? Box(x: 60, y: 70, w: 960, h: letterH)
        b.art("letters", titleBox, text: String(title), counts: true)
        // Later slides get cut-out words of their own, each true of the photo it sits on.
        var spelled: Set<String> = [facts.title]
        for slide in stride(from: 3, to: slides, by: 3) {
            let under = bases.first { $0.1.x + $0.1.w > (Double(slide) + 0.4) * W }?.0
            let options = [slide == 3 && facts.days.count > 1 ? "\(facts.days.count) days" : nil, under?.town, facts.day(under?.day)?.weekday]
            guard let word = options.compactMap({ $0 }).first(where: { $0.count <= 11 && !spelled.contains($0) }) else { continue }
            spelled.insert(word)
            let left = Double(slide) * W, w = min(760, Double(word.count) * 105), h = 130.0
            if let y = [80.0, 150, H * 0.42, H - 260].first(where: { b.isClear(Box(x: left + 60, y: $0, w: w, h: h)) }) {
                b.art("letters", Box(x: left + 60, y: y, w: w, h: h), rotation: b.tilt(3), text: word, counts: true)
            }
        }
        // Prints over the joins, high then low.
        var high = false, prints: [Box] = []
        for join in joins.dropLast() {
            high.toggle()
            guard let p = b.take(0.82, ahead: 5, max: 1) else { break }
            let w = b.rng.range(380, 450), aspect = p.isWide ? 1.28 : 0.82, width = p.isWide ? w * 1.25 : w, h = width / aspect
            var best: (Double, Box)?
            for dx in stride(from: -330.0, through: 330, by: 55) { for y in [70.0, 150, 260, H * 0.42, H - h - 260, H - h - 150, H - h - 80] {
                let box = Box(x: join + dx - width / 2, y: y, w: width, h: h)
                if box.x < 30 || box.x + width > end - 30 || !b.isClear(Box(x: box.x - 20, y: y - 20, w: width + 40, h: h + 40)) || b.hides(box) || prints.contains(where: { $0.intersection(box).area > 0.06 * box.area }) { continue }
                let crop = CropPlanner.cover(imageAspect: p.aspect, boxAspect: width / h, features: p.features)
                if b.cutsSomeone(p, crop, box) { continue }
                let cost = abs(dx) / 330 + (high == (y < H / 2) ? 0 : 0.9)
                if best == nil || cost < best!.0 { best = (cost, box) }
            } }
            guard let (_, box) = best else { b.putBack(p); continue }
            let angle = b.tilt(5)
            prints.append(box)
            b.photo(p, box, .init(rotation: angle, mount: .print))
            let tint = b.pick(["#E9C46A", "#E07A5F", "#81B29A", "#F2B5C4", "#8FB8DE"]), washi = b.pick(["washi-stripe", "washi-dots", "washi-check", "washi"])
            b.art(washi, Box(x: box.x + box.w / 2 - 95, y: box.y - 40, w: 190, h: 52), rotation: angle + b.tilt(6), tint: tint)
        }
        // Between them: people cut out of other photos, a word, a conversation.
        for slide in 0..<slides {
            let left = Double(slide) * W
            if slide % 2 == 1 {
                let near = bases.filter { $0.1.x < left + 2 * W && $0.1.x + $0.1.w > left - W }.map { Optional($0.0) }
                if let p = b.person(avoiding: near, turn: slide) {
                    let size = b.rng.range(460, 580)
                    b.cutout(p, height: size, at: [(left + W * 0.72, H - size / 2 - 20), (left + W * 0.25, H - size / 2 - 30), (left + W * 0.5, H - size / 2 - 30)], rotation: b.tilt(4))
                }
            }
            if slide % 2 == 0 || slide == slides - 1, let (theirs, mine) = slide == slides - 1 ? ("one more photo", "last one i swear") : voice.chat() {
                let w1 = Board.width(theirs, 36) + 74, w2 = Board.width(mine, 36) + 74
                let spots: [(Double, Double)] = [(60, H - 260), (420, H - 260), (60, H * 0.55), (400, 90), (60, 330), (420, H * 0.62)]
                if let (dx, y) = spots.first(where: { b.isClear(Box(x: left + $0.0, y: $0.1, w: max(w1, w2) + 70, h: 176)) }) {
                    b.bubble(theirs, x: left + dx, y: y); b.bubble(mine, x: left + dx + 70 + max(0, w1 - w2), y: y + 94, mine: true)
                }
            }
            // Every other slide, so each one lands.
            guard slide % 2 == 0 else { continue }
            let sticker = b.nextSticker(), s = b.rng.range(140, 200)
            b.pin(sticker, w: s, h: s, at: (slide == slides - 1 ? [] : [(left + W, H * 0.34), (left + W, H * 0.62)]) + [(left + 150, H * 0.42), (left + W - 160, 170), (left + 170, H - 170), (left + W / 2, 150)], rotation: b.tilt(14))
        }
    }

    /// Kraft board, grid paper, polaroids, washi and handwriting.
    static let kraft = CarouselStyle(id: "kraft", name: "Kraft", tone: .playful,
        blurb: "A scrapbook on kraft board: polaroids, torn paper, washi tape and notes in marker.", most: 17, suits: { _ in 0.86 }) { b in
        var voice = StyleVoice(b.story.facts)
        let W = b.W, H = b.H, facts = b.story.facts
        let pinks = ["#EFA9B4", "#A9C7DD", "#F2D06B", "#B7CDA4", "#E8A07C"]
        let (board, marker) = b.colourway([("ground:kraft", "#23402F"), ("ground:kraft:8F9A93", "#1E2B2A"), ("ground:kraft:D9C9AE", "#7A2E22"), ("ground:kraft:3A3734", "#F0E4CC"), ("ground:kraft:B98A78", "#3B1F1B")])
        var x = b.addSlide(board)
        // Cover: one big polaroid, the title in fat serif, the dates on a ticket.
        b.art("sheet-torn", Box(x: x + 430, y: 40, w: 700, h: 620), rotation: 3, tint: pinks[0], under: true)
        b.art("sheet-grid", Box(x: x - 50, y: H * 0.42, w: 700, h: H * 0.5), rotation: -3, under: true)
        let title = facts.title
        b.line(title, font: "font-fraunces@900", Box(x: x + 60, y: 78, w: 900, h: 190), colour: marker, align: "left", size: 190, role: "title")
        if let range = facts.range { b.line(range.lowercased(), font: "font-caveatbrush", Box(x: x + 66, y: 262, w: 640, h: 74), colour: marker, align: "left", size: 66) }
        if let p = b.take(0.86, ahead: 1) {
            let h = H - 640, w = h * 0.86
            b.photo(p, Box(x: x + 210, y: 420, w: w, h: h), .init(rotation: -2.5, mount: .polaroid, caption: voice.note(p) ?? p.town?.lowercased()))
            b.art("washi-stripe", Box(x: x + 210 + w / 2 - 130, y: 360, w: 260, h: 62), rotation: -5, tint: "#7FA98C")
        }
        b.art("ticket", Box(x: x + 24, y: 392, w: 400, h: 156), rotation: -9, text: "\(title)|\(facts.towns.first { $0 != title } ?? "good seats")|\(facts.range ?? "")|No. \(String(format: "%05d", facts.rollCount))", counts: true)
        b.pin("butterfly", w: 150, h: 150, at: [(x + 925, 470), (x + 960, 330)], rotation: 16, tint: "#4C8FC9")
        b.pin("daisy", w: 170, h: 170, at: [(x + W - 20, H - 190), (x + 930, H - 130)], rotation: 10)
        var flip = false, count = 0
        while b.hasPhotos, b.hasRoom {
            x = b.addSlide(board); flip.toggle(); count += 1
            let colour = pinks[count % pinks.count]
            // Papers first; the far one always reaches over the cut.
            b.art(count % 3 == 0 ? "sheet-lined" : "sheet-grid", Box(x: x + (flip ? 360 : -90), y: flip ? 60 : H * 0.36, w: 720, h: H * 0.55), rotation: b.tilt(4), under: true)
            b.art("sheet-torn", Box(x: x + (flip ? -110 : 520), y: flip ? H * 0.5 : 40, w: 660, h: H * 0.42), rotation: b.tilt(5), tint: colour, under: true)
            if count % 4 == 0, let wide = b.take(1.3, ahead: 6, max: 0.22, where: { $0.isWide }) {
                // One landscape print across the slide, a small one tucked under it.
                b.photo(wide, Box(x: x + 80, y: H * 0.13, w: 920, h: 690), .init(rotation: b.tilt(2.5), mount: .print))
                b.art("washi-check", Box(x: x + 420, y: H * 0.13 - 62, w: 240, h: 58), rotation: b.tilt(5), tint: "#D9705A")
                if let small = b.take(1.0, ahead: 4, max: 0.9) {
                    b.photo(small, Box(x: x + (flip ? 500 : 130), y: H - 520, w: 370, h: 370), .init(rotation: b.tilt(5), mount: .polaroid, caption: voice.caption(small)))
                }
                if let note = voice.note(wide) { b.pin("sticky", w: 230, h: 230, at: [(x + (flip ? 260 : 800), H - 240)], rotation: b.tilt(6), text: Self.wrap(note), tint: "#F7DE6E") }
                continue
            }
            if b.queue.count == 1, let last = b.take(0.86, ahead: 1) {
                // One left over gets the page to itself.
                let w = 720.0, h = min(w / 0.86, H - 420)
                b.photo(last, Box(x: x + (W - w) / 2, y: 130, w: w, h: h), .init(rotation: b.tilt(3), mount: .polaroid, caption: voice.caption(last)))
                b.art("washi-stripe", Box(x: x + W / 2 - 130, y: 72, w: 260, h: 62), rotation: b.tilt(5), tint: "#7FA98C")
                b.pin("daisy", w: 180, h: 180, at: [(x + 150, H - 130)], rotation: -10)
                continue
            }
            let back = b.take(0.84, ahead: 4), front = b.take(0.84, ahead: 4)
            let bw = 520.0, bh = bw / 0.84, fw = 450.0, fh = fw / 0.86
            if let back { b.photo(back, Box(x: x + (flip ? 496 : 64), y: 96, w: bw, h: bh), .init(rotation: flip ? 3.5 : -3.5, mount: .polaroid, caption: voice.caption(back))) }
            if let front {
                // Over the first print only where it hides nobody.
                b.photo(front, Box(x: x + (flip ? 62 : 568), y: H - fh - 120, w: fw, h: fh), .init(rotation: flip ? -4 : 3, mount: .print))
                b.art("washi-\(b.pick(["stripe", "dots", "check"]))", Box(x: x + (flip ? 62 : 568) + fw / 2 - 105, y: H - fh - 164, w: 210, h: 56), rotation: b.tilt(7), tint: b.pick(["#7FA98C", "#D9705A", "#E3B23C", "#6D97BD"]))
            }
            // The free corner beside the first print: a new day on a tag, a note, or the postmark.
            let free = (x: x + (flip ? 235 : 840), y: 250.0)
            if let day = b.newDay(back) ?? b.newDay(front) {
                b.pin("tag", w: 370, h: 170, at: [free], rotation: b.tilt(7), text: "day \(day.number)|\(day.town?.lowercased() ?? day.weekday.lowercased())")
            } else if count % 3 != 0, let back, let note = voice.note(back) {
                b.pin("sticky", w: 270, h: 270, at: [free], rotation: b.tilt(6), text: Self.wrap(note), tint: b.pick(["#F7DE6E", "#BFDDEE", "#F6C1CB"]))
            } else if let back, let clock = back.clock {
                b.pin("postmark", w: 400, h: 220, at: [free], rotation: b.tilt(10), text: "\(back.town ?? title)|\(facts.day(back.day)?.short ?? "")|\(clock)", tint: "#4A2E1B")
            }
            let corner = (x + (flip ? 810 : 280), H - 200)
            if count % 2 == 0, let p = b.person(avoiding: [back, front], turn: count), b.cutout(p, height: 440, at: [(corner.0, H - 235)], rotation: b.tilt(4)) {
            } else { b.pin(b.nextSticker(), w: 185, h: 185, at: [corner], rotation: b.tilt(14)) }
            // Something always sits on the cut.
            if count % 3 == 1 { b.pin("butterfly", w: 130, h: 130, at: [(x, H * 0.47), (x, H * 0.9), (x, 70)], rotation: b.tilt(20), tint: b.pick(["#E8873A", "#4C8FC9", "#8E6BBF"])) }
            else { b.pin("clip", w: 58, h: 150, at: [(x + (flip ? 560 : 160), 95)], rotation: b.tilt(12)) }
        }
        // The last page is the receipt: what the trip came to, counted from the roll.
        if b.hasRoom, facts.rollCount > 0 {
            x = b.addSlide(board)
            b.art("sheet-grid", Box(x: x - 80, y: H * 0.3, w: 760, h: H * 0.56), rotation: -4, under: true)
            b.art("sheet-torn", Box(x: x + 480, y: 60, w: 560, h: H * 0.5), rotation: 4, tint: pinks[1], under: true)
            var rows = [facts.title.uppercased(), facts.range ?? "", "-"]
            for day in facts.days.prefix(6) { rows.append("\(day.short)\t\(day.photoCount) photos") }
            rows += ["-", "TOTAL\t\(facts.days.reduce(0) { $0 + $1.photoCount })"]
            if let span = facts.span { rows.append("DISTANCE\t\(span) km") }
            rows += ["-", "no refunds"]
            b.art("receipt", Box(x: x + 200, y: 170, w: 620, h: min(H - 360, Double(rows.count) * 86)), rotation: 2, text: rows.joined(separator: "|"), counts: true)
            b.pin("pushpin", w: 58, h: 58, at: [(x + 510, 190)]); b.pin("heart", w: 150, h: 140, at: [(x + 900, H - 230)], rotation: 9, tint: "#C7372F")
            b.pin("daisy", w: 190, h: 190, at: [(x + 150, H - 200)], rotation: -12)
        }
    }

    static func wrap(_ s: String) -> String {
        let words = s.split(separator: " ").map(String.init)
        guard words.count > 1 else { return s }
        var lines: [String] = [], line = ""
        for w in words { if line.isEmpty { line = w } else if line.count + w.count < 9 { line += " " + w } else { lines.append(line); line = w } }
        return (lines + [line]).joined(separator: "|")
    }
    /// Dotted notebook, polaroids and a route drawn from slide to slide.
    static let fieldNotes = CarouselStyle(id: "field-notes", name: "Field Notes", tone: .playful,
        blurb: "A travel notebook. A dotted route runs through every slide, from day to day and town to town.", least: 2, most: 18,
        suits: { 0.62 + (($0.facts.days.count > 1) ? 0.18 : 0) + ($0.facts.towns.count > 1 ? 0.12 : 0) }) { b in
        var voice = StyleVoice(b.story.facts)
        let W = b.W, H = b.H, facts = b.story.facts
        let (green, red, ground) = b.colourway([("#2F5D46", "#C7432F", "ground:dots"), ("#27406B", "#D9772B", "ground:dots:F3EFE6"), ("#5B2A3C", "#2F7D78", "ground:dots:F5EDEA"), ("#33322E", "#B8862B", "ground:dots:EDEBE3")])
        // Pairs, with a wide page every third slide and the last photo on its own.
        let rest = b.queue.count - 1, body = max(1, min(17, rest <= 1 ? 1 : (rest - 1 + 1) / 2 + 1))
        // The route goes down first, under everything.
        var way: [String] = []
        let total = Double(body + 1)
        for i in 0...(body * 2 + 2) { way.append("\(min(1, (Double(i) * 0.5 + 0.12) / total)),\(i % 2 == 0 ? 0.62 : 0.3)") }
        var x = b.addSlide(ground)
        for _ in 0..<body { b.addSlide(ground) }
        b.art("trail", Box(x: 0, y: 0, w: total * W, h: H), text: way.joined(separator: "|"), tint: green, opacity: 0.8)
        if let p = b.take(0.88, ahead: 1) {
            let w = 830.0, h = min(w / 0.88, H - 460)
            b.photo(p, Box(x: x + 125, y: H - h - 95, w: w, h: h), .init(rotation: -1.6, mount: .stamp))
        }
        b.line(facts.title.uppercased(), font: "font-playfairdisplay@900", Box(x: x + 70, y: 70, w: 940, h: 160), colour: green, size: 176, role: "title")
        b.line(facts.range.map { "notes from \($0.lowercased())" } ?? "notes from the road", font: "font-nothingyoucoulddo", Box(x: x + 120, y: 236, w: 840, h: 80), colour: red, size: 62)
        b.pin("heart", w: 110, h: 100, at: [(x + W - 30, H - 150), (x + W - 40, 380)], rotation: 12, tint: red)
        var flip = false
        for slide in 1...body {
            x = Double(slide) * W; flip.toggle()
            if b.queue.isEmpty { break }
            if slide == body || b.queue.count == 1, let last = b.take(0.86, ahead: 1) {
                // The last photo gets the page to itself, and the route ends there.
                b.photo(last, Box(x: x + 200, y: 150, w: 680, h: min(680 / 0.86, H - 480)), .init(rotation: b.tilt(3), mount: .polaroid, caption: voice.caption(last), captionFont: "font-nothingyoucoulddo", captionColour: "#23402F"))
                b.line("the end", font: "font-nothingyoucoulddo", Box(x: x + 300, y: H - 170, w: 480, h: 90), colour: red, size: 74)
                b.pin("pin", w: 90, h: 126, at: [(x + 900, H - 250), (x + 180, H - 170)], tint: red)
                break
            }
            if slide % 3 == 0, b.queue.count > 2, let wide = b.take(1.3, ahead: 5, max: 0.3, where: { $0.isWide }) {
                b.photo(wide, Box(x: x + 90, y: flip ? 330 : 100, w: 900, h: 690), .init(rotation: b.tilt(2), mount: .polaroid, caption: voice.caption(wide), captionFont: "font-nothingyoucoulddo", captionColour: "#23402F"))
                if let fact = b.newDay(wide) { b.line("day \(fact.number), \((fact.town ?? fact.weekday).lowercased())", font: "font-specialelite", Box(x: x + 90, y: flip ? 180 : H - 170, w: 620, h: 60), colour: green, align: "left", size: 54) }
                else if let note = voice.note(wide) { b.line(note, font: "font-nothingyoucoulddo", Box(x: x + 90, y: flip ? 170 : H - 190, w: 640, h: 90), colour: red, align: "left", size: 76, rotation: -3) }
                b.pin(b.pick(["heart", "sparkle", "star"]), w: 150, h: 140, at: [(x + 900, flip ? 200 : H - 160)], rotation: b.tilt(12), tint: b.pick([green, red, "#D59B2D"]))
                continue
            }
            let first = b.take(0.86, ahead: 3), second = slide == body - 1 && b.queue.count < 2 ? nil : b.take(0.86, ahead: 3)
            let w = 500.0, h = w / 0.86
            if let first { b.photo(first, Box(x: x + 76, y: flip ? H - h - 175 : 92, w: w, h: h), .init(rotation: b.tilt(4), mount: .polaroid, caption: voice.caption(first), captionFont: "font-nothingyoucoulddo", captionColour: "#23402F")) }
            if let second {
                b.photo(second, Box(x: x + 510, y: flip ? 92 : H - h - 175, w: w - 4, h: h), .init(rotation: b.tilt(4), mount: .polaroid, caption: voice.caption(second), captionFont: "font-nothingyoucoulddo", captionColour: "#23402F"))
            }
            // The free corners: where we are, and something drawn.
            let a = (x: x + (flip ? 280 : 800), y: 210.0), c = (x: x + (flip ? 800 : 280), y: H - 210)
            if let fact = b.newDay(first) ?? b.newDay(second) {
                b.pin("pin", w: 84, h: 118, at: [(a.x - 150, a.y)], text: "\(fact.number)", tint: red)
                b.line("day \(fact.number)", font: "font-specialelite", Box(x: a.x - 92, y: a.y - 56, w: 290, h: 50), colour: green, align: "left", size: 46)
                b.line([fact.town?.lowercased(), fact.short.lowercased()].compactMap { $0 }.joined(separator: ", "), font: "font-nothingyoucoulddo", Box(x: a.x - 92, y: a.y + 4, w: 300, h: 52), colour: "#3A3A38", align: "left", size: 40)
            } else { b.pin(b.pick(["star", "sparkle", "burst"]), w: 140, h: 140, at: [a], rotation: b.tilt(12), tint: b.pick([green, red, "#D59B2D"])) }
            if slide % 4 == 1 { b.pin("heart", w: 170, h: 155, at: [c], rotation: b.tilt(12), tint: red) }
            else if slide % 4 == 2, let p = b.person(avoiding: [first, second], turn: slide), b.cutout(p, height: 420, at: [(c.x, H - 225)], rotation: b.tilt(3)) {}
            else { b.pin("arrow", w: 200, h: 130, at: [c], rotation: b.tilt(8), tint: green) }
            b.art("washi", Box(x: x - 70, y: flip ? 60 : H - 120, w: 170, h: 44), rotation: b.tilt(14), tint: "#C8A26B")
        }
    }

    /// Postcards from the trip: airmail edges, stamps, postmarks with the real town and date.
    static let airMail = CarouselStyle(id: "air-mail", name: "Air Mail", tone: .retro,
        blurb: "Postcards home, with stamps and postmarks from where and when each photo was taken.", least: 2, most: 16,
        suits: { $0.facts.place == nil ? 0.45 : 0.78 }) { b in
        var voice = StyleVoice(b.story.facts)
        let W = b.W, H = b.H, facts = b.story.facts, navy = "#27477A", red = "#C8372D"
        let ground = b.colourway(["ground:paper:EFE6D4", "ground:paper:DDE5E8", "ground:paper:E9DDD2"])
        let slides = max(2, min(17, 1 + b.queue.count / 2))
        // The stamps are the user's own views, printed small.
        let views = b.story.photos.filter { $0.kind == .place }
        func postage(_ b: inout Board, _ slide: Int, _ box: Box, _ angle: Double) {
            guard !views.isEmpty else { b.pin("postage", w: box.w, h: box.h, at: [(box.x + box.w / 2, box.y + box.h / 2)], rotation: angle, text: "Post|\(slide)", tint: b.pick([navy, red, "#2F6B4F"])); return }
            guard b.isClear(box) else { return }
            b.photo(views[slide % views.count], box, .init(rotation: angle, mount: .stamp, adjustments: PhotoAdjustments(contrast: 0.05, saturation: slide % 2 == 0 ? -1 : -0.3, filmLook: 0.6)))
        }
        for _ in 0..<slides { b.addSlide(ground) }
        for y in [0, H - 44] { b.art("airmail", Box(x: 0, y: y, w: Double(slides) * W, h: 44)) }
        func mark(_ p: StylePhoto?) -> String {
            let day = facts.day(p?.day)
            return "\(p?.town ?? facts.title)|\(day?.short ?? facts.shortMonth ?? "")|\(p?.clock ?? "")"
        }
        if let p = b.take(0.92, ahead: 1) {
            let w = 900.0, h = min(H - 440, w / 0.88)
            b.photo(p, Box(x: 90, y: 100, w: w, h: h), .init(mount: .print))
            b.line(facts.title == facts.place ? "greetings from" : "a few lines from", font: "font-instrumentserif-italic", Box(x: 100, y: H - 316, w: 520, h: 70), colour: navy, align: "left", size: 64)
            b.line(facts.title, font: "font-dmserifdisplay", Box(x: 96, y: H - 256, w: 700, h: 170), colour: red, align: "left", size: 158, role: "title")
            b.pin("postage", w: 190, h: 236, at: [(900, H - 215)], rotation: 4, text: "\(facts.shortMonth ?? "Post")|\(facts.rollCount)", tint: navy)
            b.art("postmark", Box(x: 640, y: H - 390, w: 460, h: 240), rotation: -9, text: mark(p), tint: "#2D3A5E", opacity: 0.85)
        }
        var closings = ["wish you were here", "back soon, probably", "more when I’m home", "save me a seat"]
        for slide in 1..<slides {
            let x = Double(slide) * W, flip = slide % 2 == 1
            if slide % 3 == 0, let wide = b.take(1.35, ahead: 7, max: 0.2, where: { $0.isWide }) {
                b.photo(wide, Box(x: x + 70, y: 120, w: 940, h: 700), .init(rotation: b.tilt(1.5), mount: .print))
                // The written side of the card.
                b.shape(Box(x: x + 70, y: 880, w: 940, h: H - 990), "#FFFBF1")
                b.shape(Box(x: x + 560, y: 915, w: 2, h: H - 1060), "#B9AE98")
                let closing = closings.count > 1 ? closings.removeFirst() : closings[0]
                b.text(voice.note(wide).map { "\($0).\n\(closing)" } ?? closing, font: "font-homemadeapple", Box(x: x + 110, y: 925, w: 420, h: H - 1070), size: 46, colour: "#2F3B52", leading: 26)
                for i in 0..<3 { b.shape(Box(x: x + 600, y: H - 250 + Double(i) * 48, w: 360, h: 2), "#B9AE98") }
                postage(&b, slide, Box(x: x + 850, y: 912, w: 118, h: 146), 0)
                b.art("postmark", Box(x: x + 590, y: 905, w: 330, h: 172), rotation: 6, text: mark(wide), tint: "#2D3A5E", opacity: 0.85)
                continue
            }
            let tall = b.take(0.86, ahead: 4), other = b.take(1.0, ahead: 4)
            let tw = 600.0, th = tw / 0.86
            if let tall { b.photo(tall, Box(x: x + (flip ? 66 : W - 66 - tw), y: 110, w: tw, h: th), .init(rotation: b.tilt(2), mount: .stamp)) }
            if let other { b.photo(other, Box(x: x + (flip ? 566 : 74), y: H - 585, w: 440, h: 440), .init(rotation: b.tilt(4), mount: .polaroid, caption: voice.caption(other), captionFont: "font-caveatbrush", captionColour: "#2F3B52")) }
            let edge = x + (flip ? 850 : 230)
            if let tall { b.art("postmark", Box(x: edge - 175, y: 150, w: 400, h: 210), rotation: b.tilt(12), text: mark(tall), tint: b.pick(["#2D3A5E", "#8C2F28"]), opacity: 0.82, counts: true) }
            if let tall, let note = voice.note(tall) { b.line(note, font: "font-homemadeapple", Box(x: x + (flip ? 736 : 56), y: 450, w: 300, h: 80), colour: "#2F3B52", size: 48, rotation: -4) }
            postage(&b, slide, Box(x: x + (flip ? 150 : 740), y: H - 330, w: 176, h: 220), b.tilt(6))
        }
    }
}
