import Foundation

// Four more looks: phone interface, transit tickets, broadsheet newsprint and two-colour risograph.

extension StyleLibrary {
    /// Phone-interface collage: lock-screen clock with real time, photo-library grids, message bubbles and media card.
    static let cameraRoll = CarouselStyle(id: "camera-roll", name: "Camera Roll", tone: .playful,
        blurb: "A phone-interface collage: lock-screen clock, photo-library grid, message bubbles and a media card.",
        suits: { 0.68 + 0.16 * min(1, Double($0.photos.count) / 18) }) { b in
        var voice = StyleVoice(b.story.facts)
        let W = b.W, H = b.H, facts = b.story.facts
        let uiGround = "ground:flat:F2F2F7", darkInk = "#1C1C1E", mutedInk = "#6E6E73", blue = "#1F87FF"

        // Cover slide: phone lock screen with the photo's real clock.
        guard let cover = b.take(W / H, ahead: 1) else { return }
        b.addSlide("ground:flat:111114")
        let full = Box(x: 0, y: 0, w: W, h: H)
        b.photo(cover, full, .init(shadow: false))

        let clockPhoto = [cover].first { $0.local != nil } ?? b.queue.first { $0.local != nil }
        let clockStr = clockPhoto?.local.map { StoryFacts.format($0, "H:mm") }
        let lockDate = clockPhoto?.local.map { StoryFacts.format($0, "EEEE, d MMMM") } ?? facts.range ?? facts.month

        // White status bar with subtle shadow so icons remain readable against bright skies.
        let statusBox = Box(x: 52, y: 26, w: W - 104, h: 36)
        if b.isClear(statusBox) { b.art("statusbar", statusBox, text: "|shadow", tint: "#FFFFFF") }

        // Place the lock-screen date and clock in the clearest open band on the cover.
        let clockH = 178.0, dateH = 44.0
        let clockBands = [102.0, H - 460, H * 0.42]
        let clockY = clockBands.first { y in b.isOpen(Box(x: 90, y: y, w: W - 180, h: dateH + clockH + 16)) }
            ?? clockBands.first { y in b.isClear(Box(x: 90, y: y, w: W - 180, h: dateH + clockH + 16)) }
        if let cy = clockY {
            if let lockDate, !lockDate.isEmpty {
                b.line(lockDate, font: "font-inter@600", Box(x: 90, y: cy, w: W - 180, h: dateH), colour: "#FFFFFF", size: 36, shadow: true)
            }
            let big = (clockStr?.isEmpty == false ? clockStr! : facts.title)
            b.line(big, font: "font-outfit@700", Box(x: 70, y: cy + 44, w: W - 140, h: clockH), colour: "#FFFFFF", size: 178, shadow: true, role: "title")
            if clockStr?.isEmpty == false {
                let pillText = cover.town ?? facts.title
                let pw = min(W - 220, Board.width(pillText, 28) + 64)
                let pillBox = Box(x: (W - pw) / 2, y: cy + 232, w: pw, h: 52)
                if b.isClear(pillBox) {
                    b.line(pillText, font: "font-inter@600", pillBox, colour: "#FFFFFF", size: 28, fill: "#1C1C20", corner: 0.48, opacity: 0.86)
                }
            }
        }

        // Cross-swipe media cards sit at known open bands so they never clip a face or slice a button icon.
        var widgetSeams: [(x: Double, y: Double, w: Double, dark: Bool, title: String, sub: String)] = []
        let footerH = 112.0
        let coverCardY = H - footerH - 216
        // Offset so the slide seam falls in the clean 25 px gap between the disc artwork and the title text.
        if b.hasPhotos {
            let cardW = 680.0, cardX = W - 172
            if b.isClear(Box(x: cardX, y: coverCardY, w: 172, h: 186)) {
                widgetSeams.append((x: cardX, y: coverCardY, w: cardW, dark: true, title: facts.title, sub: facts.range ?? "\(facts.rollCount) photos"))
            } else {
                let alt = Box(x: 68, y: H - 270, w: W - 136, h: 186)
                if b.isClear(alt) {
                    b.art("nowplaying", alt, text: "\(facts.title)|\(facts.range ?? "\(facts.rollCount) photos")|dark", counts: true)
                }
            }
        } else {
            let cardSpots = [H - 274, 110.0]
            if let y = cardSpots.first(where: { b.isClear(Box(x: 68, y: $0, w: W - 136, h: 186)) }) {
                b.art("nowplaying", Box(x: 68, y: y, w: W - 136, h: 186), text: "\(facts.title)|\(facts.range ?? "\(b.story.photos.count) photo")|dark", counts: true)
            }
        }
        _ = b.newDay(cover)

        func chrome(_ b: inout Board, x: Double, title: String, right: String, time: String?) {
            b.art("statusbar", Box(x: x + 48, y: 26, w: W - 96, h: 32), text: time ?? "", tint: darkInk)
            b.line(title, font: "font-inter@700", Box(x: x + 48, y: 74, w: 580, h: 52), colour: darkInk, align: "left", size: 42)
            if !right.isEmpty {
                b.line(right, font: "font-inter@500", Box(x: x + W - 440, y: 84, w: 392, h: 36), colour: blue, align: "right", size: 28)
            }
            b.shape(Box(x: x, y: 138, w: W, h: 1.5), "#D8D8DF")
        }

        // Alternate between crisp photo-library grids and viewer/chat collages for strong visual rhythm.
        var slideIndex = 0
        var openSeamBands: [(x: Double, y: Double)] = []
        while b.hasPhotos, b.hasRoom, b.slides < 16 {
            let x = b.addSlide(uiGround)
            slideIndex += 1
            let lead = b.queue.first!
            let day = b.newDay(lead) ?? facts.day(lead.day)
            let navTitle = slideIndex == 1 ? "Library" : (day?.town ?? lead.town ?? facts.title)
            let navRight = day?.short ?? facts.shortMonth ?? ""
            let barTime = lead.local.map { StoryFacts.format($0, "H:mm") }
            chrome(&b, x: x, title: navTitle, right: navRight, time: barTime)

            let bodyTop = 152.0, bodyH = H - bodyTop - footerH - 12
            let remaining = b.queue.count
            let hasIncomingCard = slideIndex == 1 && !widgetSeams.isEmpty
            // Alternate grid and viewer+bubbles slides unless remaining photos require dense packing near the slide cap.
            let mustPack = remaining > (15 - b.slides) * 3
            let isGridSlide = remaining >= 4 && (slideIndex % 2 == 1 || mustPack)
            let countLabel = "\(max(facts.rollCount, b.story.photos.count)) Photos"
            let rangeLabel = facts.range ?? day?.weekday ?? ""

            if isGridSlide {
                // Leave a clean lower strip on grid slides when incoming widgets or chat bubbles sit underneath.
                let cols = remaining >= 6 ? 3 : 2
                let reserveBottom = hasIncomingCard || (slideIndex % 2 == 1 && remaining <= 24)
                let rows = reserveBottom ? 2 : (remaining >= 9 && cols == 3 ? 3 : 2)
                let gap = 8.0, gridPad = 16.0, gridTop = bodyTop + 8
                let stripReserve = reserveBottom ? 236.0 : 14.0
                let gridH = bodyH - stripReserve - 8
                let cellW = (W - 2 * gridPad - Double(cols - 1) * gap) / Double(cols)
                let cellH = (gridH - Double(rows - 1) * gap) / Double(rows)
                for row in 0..<rows {
                    for col in 0..<cols {
                        guard let p = b.take(cellW / cellH, ahead: 4) else { break }
                        let bx = x + gridPad + Double(col) * (cellW + gap)
                        let by = gridTop + Double(row) * (cellH + gap)
                        b.photo(p, Box(x: bx, y: by, w: cellW, h: cellH), .init(shadow: false, corner: 0.02))
                    }
                }
                // Fill the reserved lower band with a clean message exchange beside the incoming widget (or full-width).
                if reserveBottom {
                    let stripTop = gridTop + gridH + 22
                    if hasIncomingCard, let (theirs, mine) = voice.chat() {
                        // Incoming media card ends at x + 508; tuck a crisp chat exchange neatly on the right half.
                        let chatX = x + 536.0, chatW = W - 536 - 28
                        let bh = 62.0
                        let w1 = min(chatW, Board.width(theirs, bh * 0.45) + bh * 0.9)
                        let w2 = min(chatW, Board.width(mine, bh * 0.45) + bh * 0.9)
                        let b1 = Box(x: chatX, y: stripTop + 14, w: w1, h: bh)
                        let b2 = Box(x: x + W - 28 - w2, y: stripTop + 14 + bh + 16, w: w2, h: bh)
                        if b.isClear(b1) { b.line(theirs, font: "font-inter@500", b1, colour: darkInk, size: bh * 0.44, fill: "#FFFFFF", corner: 0.46, shadow: true) }
                        if b.isClear(b2) { b.line(mine, font: "font-inter@500", b2, colour: "#FFFFFF", size: bh * 0.44, fill: blue, corner: 0.46, shadow: true) }
                    } else if !hasIncomingCard {
                        // Keep the right end open for a cross-swipe light media card if another slide follows.
                        let leaveForSeam = b.hasPhotos && b.slides < 15 && widgetSeams.count < 2
                        if leaveForSeam {
                            widgetSeams.append((x: x + W - 172, y: stripTop + 6, w: 680, dark: false, title: day?.town ?? facts.title, sub: day?.short ?? rangeLabel))
                            if let (theirs, mine) = voice.chat() {
                                let chatW = W - 224.0, bh = 62.0
                                let w1 = min(chatW, Board.width(theirs, bh * 0.45) + bh * 0.9)
                                let w2 = min(chatW, Board.width(mine, bh * 0.45) + bh * 0.9)
                                let b1 = Box(x: x + 36, y: stripTop + 14, w: w1, h: bh)
                                let b2 = Box(x: x + 36 + min(140, max(0, chatW - w2)), y: stripTop + 14 + bh + 16, w: w2, h: bh)
                                if b.isClear(b1) { b.line(theirs, font: "font-inter@500", b1, colour: darkInk, size: bh * 0.44, fill: "#FFFFFF", corner: 0.46, shadow: true) }
                                if b.isClear(b2) { b.line(mine, font: "font-inter@500", b2, colour: "#FFFFFF", size: bh * 0.44, fill: blue, corner: 0.46, shadow: true) }
                            }
                        } else if let (theirs, mine) = voice.chat() {
                            // Keep reply bubbles grouped inside a natural phone-width column rather than far-flung edges.
                            let bh = 66.0, chatX = x + 68.0, chatW = W - 136.0
                            let w1 = min(chatW, Board.width(theirs, bh * 0.45) + bh * 0.95)
                            let w2 = min(chatW, Board.width(mine, bh * 0.45) + bh * 0.95)
                            let b1 = Box(x: chatX, y: stripTop + 14, w: w1, h: bh)
                            let b2X = min(chatX + chatW - w2, chatX + w1 + 140)
                            let b2 = Box(x: max(chatX + 60, b2X), y: stripTop + 14 + bh + 18, w: w2, h: bh)
                            if b.isClear(b1) { b.line(theirs, font: "font-inter@500", b1, colour: darkInk, size: bh * 0.44, fill: "#FFFFFF", corner: 0.46, shadow: true) }
                            if b.isClear(b2) { b.line(mine, font: "font-inter@500", b2, colour: "#FFFFFF", size: bh * 0.44, fill: blue, corner: 0.46, shadow: true) }
                        }
                    }
                }
                b.art("camrollbar", Box(x: x, y: H - footerH, w: W, h: footerH), text: "\(countLabel)|\(rangeLabel)")
                if b.hasPhotos, b.slides < 15 { openSeamBands.append((x: x + W, y: H - footerH - 34)) }
            } else if remaining >= 2 {
                // Viewer & message collage: rounded main photo + secondary photo + chat bubbles in clean open UI space.
                let m = 44.0
                let flip = slideIndex % 2 == 0
                let incomingOnLeft = widgetSeams.last.map { $0.x + $0.w > x + 10 } ?? false
                let topCardH = bodyH * 0.54
                let topCardW = W - 2 * m
                if let main = b.take(topCardW / topCardH, ahead: 4) {
                    let mainBox = Box(x: x + m, y: bodyTop + 16, w: topCardW, h: topCardH)
                    b.photo(main, mainBox, .init(shadow: true, corner: 0.04))
                    let meta = [main.town, main.clock].compactMap { $0 }.joined(separator: "  ·  ")
                    if !meta.isEmpty {
                        b.line(meta, font: "font-inter@500", Box(x: x + m + 4, y: mainBox.y + mainBox.h + 14, w: topCardW - 8, h: 30), colour: mutedInk, align: flip ? "right" : "left", size: 24)
                    }
                }
                let lowY = bodyTop + 16 + topCardH + 56
                let lowH = max(210, H - footerH - 26 - lowY)
                let subW = min(440.0, lowH * 1.18)
                // Always keep the left open if a light media card crossed in from the previous slide.
                let placeRight = incomingOnLeft || !flip
                let subX = placeRight ? x + W - m - subW : x + m
                if let sub = b.take(subW / lowH, ahead: 4) {
                    b.photo(sub, Box(x: subX, y: lowY, w: subW, h: lowH), .init(shadow: true, corner: 0.05))
                }
                if !incomingOnLeft, let (theirs, mine) = voice.chat() {
                    let chatX = placeRight ? x + m : x + m + subW + 28
                    let chatW = W - 2 * m - subW - 28
                    let bh = 66.0
                    let w1 = min(chatW, Board.width(theirs, bh * 0.45) + bh * 0.92)
                    let w2 = min(chatW, Board.width(mine, bh * 0.45) + bh * 0.92)
                    let b1 = Box(x: chatX, y: lowY + (lowH - 2 * bh - 20) / 2, w: w1, h: bh)
                    let b2 = Box(x: chatX + max(0, chatW - w2), y: b1.y + bh + 20, w: w2, h: bh)
                    if b.isClear(b1) { b.line(theirs, font: "font-inter@500", b1, colour: darkInk, size: bh * 0.44, fill: "#FFFFFF", corner: 0.46, shadow: true) }
                    if b.isClear(b2) { b.line(mine, font: "font-inter@500", b2, colour: "#FFFFFF", size: bh * 0.44, fill: blue, corner: 0.46, shadow: true) }
                } else if incomingOnLeft {
                    // Structured photo-info header above the incoming media card so the left column feels intentional.
                    let infoW = W - 2 * m - subW - 28
                    let note = day.map { "\($0.weekday), \($0.short)" } ?? rangeLabel
                    let nBox = Box(x: x + m, y: lowY + 12, w: infoW, h: 38)
                    if b.isClear(nBox) {
                        b.line(note, font: "font-inter@700", nBox, colour: darkInk, align: "left", size: 30)
                    }
                    let countSub = day.map { "\($0.photoCount) photos" } ?? countLabel
                    let cBox = Box(x: x + m, y: lowY + 56, w: infoW, h: 30)
                    if b.isClear(cBox) {
                        b.line(countSub, font: "font-inter@500", cBox, colour: mutedInk, align: "left", size: 24)
                    }
                }
                b.art("camrollbar", Box(x: x, y: H - footerH, w: W, h: footerH), text: "\(countLabel)|\(day?.short ?? rangeLabel)")
                if b.hasPhotos, b.slides < 15 { openSeamBands.append((x: x + W, y: H - footerH - 34)) }
            } else if let last = b.take(0.88, ahead: 1) {
                // Closing viewer slide: large rounded photo, real timestamp/town caption and chat exchange.
                let m = 52.0, cardW = W - 2 * m, cardH = min(bodyH * 0.64, cardW / 0.88)
                let photoBox = Box(x: x + m, y: bodyTop + 18, w: cardW, h: cardH)
                b.photo(last, photoBox, .init(shadow: true, corner: 0.045))
                let meta = [last.town, day?.short, last.clock].compactMap { $0 }.joined(separator: "  ·  ")
                if !meta.isEmpty {
                    b.line(meta, font: "font-inter@500", Box(x: x + m + 4, y: photoBox.y + photoBox.h + 16, w: cardW - 8, h: 30), colour: mutedInk, align: "left", size: 24)
                }
                let incomingOnLeft = widgetSeams.last.map { $0.x + $0.w > x + 10 } ?? false
                if !incomingOnLeft, let (theirs, mine) = voice.chat() {
                    let y0 = photoBox.y + photoBox.h + 62
                    let bh = 70.0
                    let w1 = min(W - 140, Board.width(theirs, bh * 0.45) + bh * 0.95)
                    let w2 = min(W - 140, Board.width(mine, bh * 0.45) + bh * 0.95)
                    let b1 = Box(x: x + m, y: y0, w: w1, h: bh)
                    let b2 = Box(x: x + W - m - w2, y: y0 + bh + 18, w: w2, h: bh)
                    if b.isClear(b1) { b.line(theirs, font: "font-inter@500", b1, colour: darkInk, size: bh * 0.44, fill: "#FFFFFF", corner: 0.46, shadow: true) }
                    if b.isClear(b2) { b.line(mine, font: "font-inter@500", b2, colour: "#FFFFFF", size: bh * 0.44, fill: blue, corner: 0.46, shadow: true) }
                }
                b.art("camrollbar", Box(x: x, y: H - footerH, w: W, h: footerH), text: "\(countLabel)|\(rangeLabel)")
            }
        }

        // Render cross-swipe media cards where both sides are clear of faces.
        var crossed = 0
        for seam in widgetSeams where crossed < 2 {
            let box = Box(x: seam.x, y: seam.y, w: seam.w, h: 186)
            guard box.x + box.w < Double(b.slides) * W - 20, b.isClear(box) else { continue }
            b.art("nowplaying", box, text: "\(seam.title)|\(seam.sub)|\(seam.dark ? "dark" : "light")", counts: true)
            crossed += 1
        }
        // Guarantee at least two objects cross a swipe when there are multiple slides, using clean header/footer bands.
        if b.slides >= 2, crossed < 2 {
            let seamX = Double(min(b.slides - 1, max(1, b.slides / 2))) * W
            let pill = facts.shortMonth ?? facts.title
            let pw = min(320, max(180, Board.width(pill, 24) + 56))
            let topBox = Box(x: seamX - pw / 2, y: 74, w: pw, h: 48)
            if b.isClear(topBox) {
                b.line(pill, font: "font-inter@600", topBox, colour: "#FFFFFF", size: 24, fill: blue, corner: 0.46, shadow: true)
                crossed += 1
            }
        }
        if b.slides >= 2, crossed < 2 {
            let seamX = Double(b.slides - 1) * W
            let label = "\(max(facts.rollCount, b.story.photos.count)) photos"
            let cw = min(340, max(200, Board.width(label, 24) + 56))
            let footBox = Box(x: seamX - cw / 2, y: H - footerH - 24, w: cw, h: 48)
            if b.isClear(footBox) {
                b.line(label, font: "font-inter@600", footBox, colour: darkInk, size: 24, fill: "#FFFFFF", corner: 0.46, shadow: true)
            }
        }
        _ = openSeamBands
    }

    /// Boarding pass and ticket pages with real town, date, time and photo count, joined by perforations across swipes.
    static let ticketStub = CarouselStyle(id: "ticket-stub", name: "Ticket Stub", tone: .retro,
        blurb: "Boarding pass and ticket pages printed with town, date, time and photo count, perforated across swipes.",
        suits: { 0.66 + ($0.facts.place == nil ? 0 : 0.16) + ($0.facts.towns.count > 1 ? 0.08 : 0) }) { b in
        var voice = StyleVoice(b.story.facts)
        let W = b.W, H = b.H, facts = b.story.facts
        let stock = "ground:paper:F4EDE0", ink = "#1B222C", muted = "#5F6670", rule = "#C8BDA9"
        let accents = ["#18365E", "#BE362A", "#1E5242", "#B8741E"]

        let totalPhotos = b.queue.count
        let interiorSlides: Int
        if totalPhotos <= 1 {
            interiorSlides = 0
        } else if totalPhotos <= 12 {
            interiorSlides = max(1, (totalPhotos - 1 + 1) / 2)
        } else {
            interiorSlides = max(1, min(17, Int(ceil(Double(totalPhotos - 1) / 2.3))))
        }
        let slides = min(Board.maxSlides, 1 + interiorSlides)
        for _ in 0..<slides { b.addSlide(stock, grain: 0.04) }
        let stripW = Double(slides) * W

        // Continuous horizontal perforation and bottom transit track cross every swipe.
        let stubY = H - 284.0
        b.art("perfline", Box(x: 0, y: stubY - 10, w: stripW, h: 20), tint: "#5C5346")
        b.shape(Box(x: 0, y: H - 24, w: stripW, h: 24), accents[0])

        func field(_ b: inout Board, label: String, value: String, x: Double, y: Double, w: Double, accent: String = ink) {
            b.line(label, font: "font-jetbrainsmono@600", Box(x: x, y: y, w: w, h: 20), colour: muted, align: "left", size: 16, tracking: 2)
            b.line(value.isEmpty ? "—" : value, font: "font-jetbrainsmono@700", Box(x: x, y: y + 23, w: w, h: 36), colour: accent, align: "left", size: 28)
        }

        // Cover slide: master boarding pass.
        let m = 56.0
        b.shape(Box(x: 0, y: 0, w: W, h: 122), accents[0])
        b.line("BOARDING PASS", font: "font-jetbrainsmono@700", Box(x: m, y: 38, w: 500, h: 46), colour: "#F7F1E3", align: "left", size: 32, tracking: 4)
        b.line(facts.shortMonth?.uppercased() ?? "ADMIT ALL", font: "font-jetbrainsmono@600", Box(x: W - m - 360, y: 42, w: 360, h: 38), colour: "#D8E4F2", align: "right", size: 26, tracking: 2)

        b.line(facts.title.uppercased(), font: "font-bebasneue", Box(x: m, y: 146, w: W - 2 * m, h: 142), colour: ink, align: "left", size: 152, tracking: 3, role: "title")
        b.shape(Box(x: m, y: 294, w: W - 2 * m, h: 2), rule)

        let coverPhoto = b.take(1.05, ahead: 1)
        let coverDay = facts.day(coverPhoto?.day) ?? facts.days.first
        let colW = (W - 2 * m) / 3
        field(&b, label: "DATE", value: (facts.range ?? coverDay?.short ?? "—").uppercased(), x: m, y: 312, w: colW - 12)
        field(&b, label: "TIME", value: (coverPhoto?.clock ?? StoryFacts.clock(coverDay?.first) ?? "—").uppercased(), x: m + colW, y: 312, w: colW - 12)
        field(&b, label: "PHOTOS", value: "\(max(facts.rollCount, b.story.photos.count))", x: m + 2 * colW, y: 312, w: colW, accent: accents[1])
        b.shape(Box(x: m, y: 386, w: W - 2 * m, h: 2), rule)

        if let p = coverPhoto {
            let photoTop = 410.0, photoH = stubY - photoTop - 36
            b.photo(p, Box(x: m, y: photoTop, w: W - 2 * m, h: photoH), .init(mountColour: "#FFFDF8", border: 0.012, shadow: true))
        }
        // Cover tear-off stub below the horizontal perforation.
        let stubTop = stubY + 26
        let serial = String(format: "%05d", max(1, facts.rollCount))
        b.art("barcode", Box(x: m, y: stubTop + 12, w: 300, h: 148), text: serial, counts: true)
        field(&b, label: "NOTE", value: (coverPhoto?.town ?? facts.towns.first ?? facts.title).uppercased(), x: m + 332, y: stubTop + 14, w: 330)
        field(&b, label: "DAYS", value: facts.days.count > 1 ? "\(facts.days.count) DAYS" : (coverDay?.weekday.uppercased() ?? "01"), x: m + 332, y: stubTop + 98, w: 330)
        b.art("stubstamp", Box(x: W - m - 262, y: stubTop + 34, w: 224, h: 118), rotation: -6, text: "\(facts.title)|NO. \(serial)", tint: accents[1], counts: true)
        _ = b.newDay(coverPhoto)

        // Distribute photo counts across interior slides so triple and double tickets interleave instead of clumping.
        var quota: [Int] = []
        if slides > 1 {
            let interior = slides - 1
            let rem = b.queue.count
            let base = rem / interior
            let extra = rem % interior
            quota = (0..<interior).map { i in
                // Spread the extra photos evenly across the carousel rather than packing them all on slides 2..4.
                let step = extra > 0 ? max(1, interior / extra) : interior + 1
                return base + ((i % step == 0 && (i / step) < extra) ? 1 : 0)
            }
            // Adjust in case rounding left a slight difference.
            var diff = rem - quota.reduce(0, +)
            for i in quota.indices where diff != 0 {
                if diff > 0, quota[i] < 3 { quota[i] += 1; diff -= 1 }
                else if diff < 0, quota[i] > 1 { quota[i] -= 1; diff += 1 }
            }
        }

        // Interior ticket pages.
        for slide in 1..<slides {
            let x = Double(slide) * W
            let accent = accents[slide % accents.count]
            let left = b.queue.count
            guard left > 0 else { break }

            let peek = b.queue.first!
            let day = b.newDay(peek) ?? facts.day(peek.day)
            b.shape(Box(x: x, y: 0, w: W, h: 96), accent)
            b.line("TICKET \(String(format: "%02d", slide + 1)) / \(String(format: "%02d", slides))", font: "font-jetbrainsmono@700", Box(x: x + m, y: 28, w: 460, h: 40), colour: "#FFFDF8", align: "left", size: 26, tracking: 3)
            b.line((peek.town ?? day?.town ?? facts.title).uppercased(), font: "font-jetbrainsmono@600", Box(x: x + W - m - 460, y: 28, w: 460, h: 40), colour: "#F4EDE0", align: "right", size: 26, tracking: 2)

            let bodyTop = 126.0, bodyBottom = stubY - 30, bodyH = bodyBottom - bodyTop
            let targetHere = min(left, max(1, min(3, quota.indices.contains(slide - 1) ? quota[slide - 1] : 2)))
            var placed: [StylePhoto] = []

            if targetHere >= 3, left >= 3 {
                // Triple express ticket: 1 wide frame above 2 square compartments.
                let gap = 24.0, topH = bodyH * 0.54, botH = bodyH - topH - gap, halfW = (W - 2 * m - gap) / 2
                if let p1 = b.take((W - 2 * m) / topH, ahead: 4) {
                    b.photo(p1, Box(x: x + m, y: bodyTop, w: W - 2 * m, h: topH), .init(mountColour: "#FFFDF8", border: 0.01, shadow: true))
                    placed.append(p1)
                }
                for i in 0..<2 {
                    if let p = b.take(halfW / botH, ahead: 4) {
                        b.photo(p, Box(x: x + m + Double(i) * (halfW + gap), y: bodyTop + topH + gap, w: halfW, h: botH), .init(mountColour: "#FFFDF8", border: 0.01, shadow: true))
                        placed.append(p)
                    }
                }
            } else if targetHere == 2, left >= 2 {
                // Split double ticket with dense, structured transit manifest box so there is no dead beige space.
                let gap = 28.0
                if slide % 2 == 1 {
                    let topH = bodyH * 0.56, botH = bodyH - topH - gap
                    let botW = (W - 2 * m) * 0.58
                    if let p1 = b.take((W - 2 * m) / topH, ahead: 4) {
                        b.photo(p1, Box(x: x + m, y: bodyTop, w: W - 2 * m, h: topH), .init(mountColour: "#FFFDF8", border: 0.01, shadow: true))
                        placed.append(p1)
                    }
                    if let p2 = b.take(botW / botH, ahead: 4) {
                        b.photo(p2, Box(x: x + m, y: bodyTop + topH + gap, w: botW, h: botH), .init(mountColour: "#FFFDF8", border: 0.01, shadow: true))
                        placed.append(p2)
                    }
                    let noteX = x + m + botW + 26, noteW = W - 2 * m - botW - 26, noteY = bodyTop + topH + gap
                    b.shape(Box(x: noteX, y: noteY, w: noteW, h: botH), "#EAE0CC")
                    b.shape(Box(x: noteX, y: noteY, w: noteW, h: 8), accent)
                    let note = placed.first.flatMap { voice.note($0) } ?? day?.weekday ?? facts.title
                    b.text(note.uppercased(), font: "font-bebasneue", Box(x: noteX + 20, y: noteY + 22, w: noteW - 40, h: 108), size: 52, colour: ink, leading: 4)
                    let ref = placed.last ?? placed.first ?? peek
                    let refTown = (ref.town ?? day?.town ?? facts.title).uppercased()
                    let f1 = noteY + 126, step = max(68.0, (botH - 144) / 3)
                    b.shape(Box(x: noteX + 20, y: f1 - 10, w: noteW - 40, h: 1.5), rule)
                    field(&b, label: "STOP", value: refTown, x: noteX + 20, y: f1, w: noteW - 40)
                    field(&b, label: "CLOCK", value: (ref.clock ?? "—").uppercased(), x: noteX + 20, y: f1 + step, w: noteW - 40)
                    let countNote = day.map { "\($0.photoCount) FRAMES" } ?? "\(facts.rollCount) FRAMES"
                    field(&b, label: "ROLL", value: countNote, x: noteX + 20, y: f1 + step * 2, w: noteW - 40, accent: accent)
                } else {
                    let leftW = (W - 2 * m - gap) * 0.54, rightW = W - 2 * m - gap - leftW
                    if let p1 = b.take(leftW / bodyH, ahead: 4) {
                        b.photo(p1, Box(x: x + m, y: bodyTop, w: leftW, h: bodyH), .init(mountColour: "#FFFDF8", border: 0.01, shadow: true))
                        placed.append(p1)
                    }
                    let rightH = bodyH * 0.62
                    if let p2 = b.take(rightW / rightH, ahead: 4) {
                        b.photo(p2, Box(x: x + m + leftW + gap, y: bodyTop, w: rightW, h: rightH), .init(mountColour: "#FFFDF8", border: 0.01, shadow: true))
                        placed.append(p2)
                    }
                    let boxX = x + m + leftW + gap, boxY = bodyTop + rightH + 24, boxH = bodyBottom - boxY
                    b.shape(Box(x: boxX, y: boxY, w: rightW, h: boxH), "#EAE0CC")
                    b.shape(Box(x: boxX, y: boxY, w: rightW, h: 8), accent)
                    let dayLabel = day.map { String(format: "%02d · %@", $0.number, $0.weekday.prefix(3).uppercased()) } ?? String(format: "%02d", slide + 1)
                    field(&b, label: "DAY", value: dayLabel, x: boxX + 22, y: boxY + 24, w: rightW - 44, accent: accent)
                    b.shape(Box(x: boxX + 22, y: boxY + 94, w: rightW - 44, h: 1.5), rule)
                    let subTime = placed.last?.clock ?? placed.first?.clock ?? ""
                    field(&b, label: "TIME", value: subTime.uppercased(), x: boxX + 22, y: boxY + 108, w: rightW - 44)
                    b.shape(Box(x: boxX + 22, y: boxY + 178, w: rightW - 44, h: 1.5), rule)
                    let subTown = (placed.last?.town ?? placed.first?.town ?? day?.town ?? facts.title).uppercased()
                    field(&b, label: "STOP", value: subTown, x: boxX + 22, y: boxY + 192, w: rightW - 44)
                }
            } else if let p1 = b.take((W - 2 * m) / bodyH, ahead: 3) {
                b.photo(p1, Box(x: x + m, y: bodyTop, w: W - 2 * m, h: bodyH), .init(mountColour: "#FFFDF8", border: 0.012, shadow: true))
                placed.append(p1)
            }

            // Printed tear-off stub below the horizontal perforation (town, date, time, photo count).
            let ref = placed.first ?? peek
            let refDay = facts.day(ref.day) ?? day
            let stubCol = (W - 2 * m - 236) / 2
            field(&b, label: "NOTE", value: (ref.town ?? refDay?.town ?? facts.title).uppercased(), x: x + m, y: stubTop + 14, w: stubCol - 12)
            field(&b, label: "DATE", value: (refDay?.short ?? facts.shortMonth ?? "—").uppercased(), x: x + m + stubCol, y: stubTop + 14, w: stubCol - 12)
            field(&b, label: "TIME", value: (ref.clock ?? StoryFacts.clock(refDay?.first) ?? "—").uppercased(), x: x + m, y: stubTop + 102, w: stubCol - 12)
            let dayCount = refDay.map { "\($0.photoCount) PHOTOS" } ?? "\(facts.rollCount) PHOTOS"
            field(&b, label: "COUNT", value: dayCount, x: x + m + stubCol, y: stubTop + 102, w: stubCol - 12, accent: accent)
            if slide % 2 == 1 {
                b.art("barcode", Box(x: x + W - m - 220, y: stubTop + 18, w: 220, h: 140), text: String(format: "%02d-%04d", slide + 1, facts.rollCount), counts: true)
            } else {
                let stampTown = ref.town ?? refDay?.town ?? facts.title
                b.art("stubstamp", Box(x: x + W - m - 252, y: stubTop + 32, w: 224, h: 118), rotation: b.tilt(6), text: "\(stampTown)|\(refDay?.short ?? "PASS")", tint: accent, counts: true)
            }
        }

        // Vertical perforated tear seams and symmetric tear-tabs straddling swipe boundaries cleanly.
        let stubFraction = String(format: "%.3f", stubY / H)
        for seam in 1..<slides {
            let seamX = Double(seam) * W
            b.art("perfseam", Box(x: seamX - 24, y: 0, w: 48, h: H), text: stubFraction, tint: "#CFC5B3")
            if seam % 2 == 1 {
                let tabW = 290.0, tabH = 50.0
                let tabBox = Box(x: seamX - tabW / 2, y: stubY - tabH / 2, w: tabW, h: tabH)
                if b.isClear(tabBox) {
                    b.art("teartab", tabBox, text: "PASS \(String(format: "%02d", seam))|NO. \(String(format: "%02d", seam + 1))", tint: accents[seam % accents.count], counts: true)
                }
            }
        }
    }

    /// Black and white newsprint broadsheet: multi-column front page, halftone-feeling monochrome plates and fact headlines.
    static let sundayPaper = CarouselStyle(id: "sunday-paper", name: "Sunday Paper", tone: .editorial,
        blurb: "Black-and-white newsprint: multi-column front page, monochrome plates and headlines built from real facts.",
        suits: { 0.68 + ($0.facts.days.count > 1 ? 0.14 : 0) }) { b in
        var voice = StyleVoice(b.story.facts)
        let W = b.W, H = b.H, facts = b.story.facts
        let newsprint = "ground:paper:EAE4D7", ink = "#141413", charcoal = "#363532", muted = "#5C5A54"
        // Slightly lifted shadows and open exposure keep monochrome newsprint faces readable.
        let bw = PhotoAdjustments(exposure: 0.14, contrast: 0.12, saturation: -1, filmLook: 0.36)
        let m = 48.0, gutter = 24.0
        let colW = (W - 2 * m - 2 * gutter) / 3

        // Cover front page.
        var x = b.addSlide(newsprint, grain: 0.085)
        let earW = 196.0, earH = 82.0
        b.shape(Box(x: x + m, y: 40, w: earW, h: earH), "#E0D9CA")
        b.shape(Box(x: x + m, y: 40, w: earW, h: 2), ink); b.shape(Box(x: x + m, y: 40 + earH - 2, w: earW, h: 2), ink)
        b.line((facts.shortMonth ?? "SUNDAY").uppercased(), font: "font-inter@700", Box(x: x + m + 8, y: 50, w: earW - 16, h: 30), colour: ink, size: 22, tracking: 2)
        b.line("EDITION", font: "font-inter@500", Box(x: x + m + 8, y: 84, w: earW - 16, h: 24), colour: muted, size: 17, tracking: 3)

        b.shape(Box(x: x + W - m - earW, y: 40, w: earW, h: earH), "#E0D9CA")
        b.shape(Box(x: x + W - m - earW, y: 40, w: earW, h: 2), ink); b.shape(Box(x: x + W - m - earW, y: 40 + earH - 2, w: earW, h: 2), ink)
        b.line("\(max(facts.rollCount, b.story.photos.count)) FRAMES", font: "font-inter@700", Box(x: x + W - m - earW + 8, y: 50, w: earW - 16, h: 30), colour: ink, size: 21, tracking: 1.5)
        b.line(facts.days.count > 1 ? "\(facts.days.count) DAYS" : "SPECIAL", font: "font-inter@500", Box(x: x + W - m - earW + 8, y: 84, w: earW - 16, h: 24), colour: muted, size: 17, tracking: 3)

        b.line("THE SUNDAY PAPER", font: "font-playfairdisplay@900", Box(x: x + m + earW + 16, y: 36, w: W - 2 * m - 2 * earW - 32, h: 92), colour: ink, size: 68)
        b.art("newsrule", Box(x: x + m, y: 132, w: W - 2 * m, h: 22), tint: ink)

        let datelineY = 158.0
        b.line((facts.country ?? facts.place ?? "ARCHIVE EDITION").uppercased(), font: "font-inter@600", Box(x: x + m, y: datelineY, w: 320, h: 26), colour: charcoal, align: "left", size: 18, tracking: 2)
        b.line((facts.range ?? facts.month ?? "PHOTOGRAPHIC SUPPLEMENT").uppercased(), font: "font-inter@600", Box(x: x + m + 260, y: datelineY, w: W - 2 * m - 520, h: 26), colour: ink, size: 18, tracking: 2)
        b.line("NO. \(String(format: "%03d", max(1, facts.rollCount)))", font: "font-inter@600", Box(x: x + W - m - 260, y: datelineY, w: 260, h: 26), colour: charcoal, align: "right", size: 18, tracking: 2)
        b.shape(Box(x: x + m, y: datelineY + 32, w: W - 2 * m, h: 2), ink)

        // Banner headline built strictly from real facts.
        let headline: String
        if facts.days.count > 1, let place = facts.place {
            headline = "\(facts.days.count) Days in \(place)"
        } else if facts.towns.count > 1 {
            headline = facts.towns.prefix(2).joined(separator: " to ")
        } else if let place = facts.place, let sm = facts.shortMonth {
            headline = "\(place), \(sm)"
        } else {
            headline = facts.title
        }
        b.line(headline, font: "font-playfairdisplay@900", Box(x: x + m, y: 204, w: W - 2 * m, h: 112), colour: ink, size: 104, role: "title")

        var deckParts: [String] = []
        if facts.rollCount > 0 { deckParts.append("\(facts.rollCount) frames recorded") }
        if let span = facts.span { deckParts.append("across \(span) km") }
        else if let range = facts.range { deckParts.append(range) }
        if !deckParts.isEmpty {
            b.line(deckParts.joined(separator: "  —  "), font: "font-instrumentserif-italic", Box(x: x + m, y: 318, w: W - 2 * m, h: 42), colour: charcoal, size: 34)
        }
        b.shape(Box(x: x + m, y: 368, w: W - 2 * m, h: 1.5), ink)

        // Three-column front page.
        let colTop = 386.0, colBottom = H - 56.0, colH = colBottom - colTop
        let wideColW = colW * 2 + gutter
        let col3X = x + m + wideColW + gutter
        b.shape(Box(x: x + m + wideColW + gutter / 2, y: colTop, w: 1.5, h: colH), "#8A857B")

        if let lead = b.take(wideColW / (colH - 94), ahead: 1) {
            let leadH = colH - 94
            b.photo(lead, Box(x: x + m, y: colTop, w: wideColW, h: leadH), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
            let cap = [lead.town, facts.day(lead.day)?.short, lead.clock, voice.note(lead)].compactMap { $0 }.prefix(3).joined(separator: " · ")
            b.line(cap.isEmpty ? facts.title : cap, font: "font-instrumentserif-italic", Box(x: x + m, y: colTop + leadH + 14, w: wideColW, h: 36), colour: charcoal, align: "left", size: 28)
            b.art("halftoneband", Box(x: x + m, y: colBottom - 26, w: wideColW, h: 24), tint: ink, opacity: 0.45)
            _ = b.newDay(lead)
        }

        // Column 3: compact factual index (each day on one clean line) + second column plate.
        b.shape(Box(x: col3X, y: colTop, w: colW, h: 36), ink)
        b.line("INDEX & ROLL", font: "font-inter@700", Box(x: col3X + 10, y: colTop + 6, w: colW - 20, h: 24), colour: "#F4EFE4", size: 17, tracking: 3)

        var dispatchLines: [String] = []
        for d in facts.days.prefix(5) {
            let tag = d.town ?? d.short
            dispatchLines.append("Day \(d.number) · \(tag) — \(d.photoCount)")
        }
        if dispatchLines.isEmpty {
            dispatchLines.append("\(b.story.photos.count) plates in this edition.")
        }
        if let first = facts.days.first, let a = StoryFacts.clock(first.first), let z = StoryFacts.clock(first.last), a != z {
            dispatchLines.append("Clock: \(a) – \(z).")
        }
        let hasCol3Photo = b.queue.count >= 2
        let textBoxH = hasCol3Photo ? min(270.0, colH * 0.34) : (colH - 64)
        b.text(dispatchLines.joined(separator: "\n"), font: "font-instrumentserif", Box(x: col3X, y: colTop + 48, w: colW, h: textBoxH), size: 25, colour: ink, leading: 9)

        if hasCol3Photo, let p2 = b.take(colW / (colH - textBoxH - 110), ahead: 4) {
            let py = colTop + 48 + textBoxH + 18, ph = colBottom - py - 46
            b.shape(Box(x: col3X, y: py - 12, w: colW, h: 1.5), ink)
            b.photo(p2, Box(x: col3X, y: py, w: colW, h: ph), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
            let sub = [p2.town, p2.clock].compactMap { $0 }.joined(separator: ", ")
            if !sub.isEmpty {
                b.line(sub, font: "font-instrumentserif-italic", Box(x: col3X, y: py + ph + 10, w: colW, h: 30), colour: charcoal, align: "left", size: 24)
            }
        }

        // Track used headlines so consecutive pages never repeat the exact same banner.
        var usedHeadlines: Set<String> = [headline]
        func nextHeadline(for p: StylePhoto, day: StoryFacts.Day?, pageNum: Int) -> String {
            var candidates: [String] = []
            if let d = day {
                if let town = p.town ?? d.town {
                    candidates.append("Day \(d.number): \(town)")
                    candidates.append("\(d.weekday) in \(town)")
                    candidates.append("\(town), \(d.short)")
                }
                candidates.append("\(d.weekday), \(d.short)")
                candidates.append("\(d.photoCount) Frames — \(d.short)")
            }
            if let town = p.town, let clock = p.clock { candidates.append("\(town) at \(clock)") }
            if let town = p.town { candidates.append("\(town) Dispatch") }
            candidates.append("\(facts.title) — Page \(pageNum)")
            if let fresh = candidates.first(where: { !usedHeadlines.contains($0) }) {
                usedHeadlines.insert(fresh)
                return fresh
            }
            return candidates.last ?? facts.title
        }

        // Interior broadsheet pages.
        var page = 1
        var hasCenterfold = false
        while b.hasPhotos, b.hasRoom, b.slides < 16 {
            page += 1
            x = Double(b.slides) * W

            func folio(_ b: inout Board, _ sx: Double, _ num: Int) {
                b.line("THE SUNDAY PAPER", font: "font-playfairdisplay@800", Box(x: sx + m, y: 34, w: 380, h: 30), colour: ink, align: "left", size: 22)
                b.line((facts.month ?? "").uppercased(), font: "font-inter@600", Box(x: sx + W / 2 - 180, y: 36, w: 360, h: 26), colour: muted, size: 17, tracking: 3)
                b.line("PAGE \(num)", font: "font-inter@700", Box(x: sx + W - m - 220, y: 36, w: 220, h: 26), colour: ink, align: "right", size: 18, tracking: 2)
                b.shape(Box(x: sx + m, y: 72, w: W - 2 * m, h: 2), ink)
            }

            // Centerfold double-page spread: wide landscape plate crossing the gutter safely, flanked by editorial columns.
            if !hasCenterfold, page >= 2, b.slides + 2 <= Board.maxSlides, b.queue.count >= 4 {
                let spreadW = 1.62 * W, spreadH = H * 0.56
                let spreadBox = Box(x: x + W - spreadW / 2, y: 204, w: spreadW, h: spreadH)
                let snap = b
                if let wide = b.take(spreadW / spreadH, ahead: 10, max: 0.95, where: { q in
                    q.isWide && !snap.cutsSomeone(q, CropPlanner.cover(imageAspect: q.aspect, boxAspect: spreadW / spreadH, features: q.features), spreadBox)
                }) {
                    hasCenterfold = true
                    b.addSlide(newsprint, grain: 0.085); folio(&b, x, page)
                    page += 1
                    b.addSlide(newsprint, grain: 0.085); folio(&b, x + W, page)
                    let spreadDay = b.newDay(wide) ?? facts.day(wide.day)
                    let spreadHead = [wide.town ?? spreadDay?.town ?? facts.title, spreadDay?.short].compactMap { $0 }.joined(separator: "  —  ")
                    usedHeadlines.insert(spreadHead)
                    b.line(spreadHead, font: "font-playfairdisplay@900", Box(x: x + m, y: 92, w: 2 * W - 2 * m, h: 96), colour: ink, size: 86)
                    b.photo(wide, spreadBox, .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))

                    // Flanking editorial sidebars on the outer margins of the centerfold spread.
                    let sideW = spreadBox.x - (x + m) - 18
                    if sideW >= 110 {
                        let leftCaption = [wide.town ?? spreadDay?.town ?? facts.title, spreadDay?.short, wide.clock].compactMap { $0 }.joined(separator: "\n")
                        b.shape(Box(x: x + m, y: 204, w: sideW, h: 3), ink)
                        b.text(leftCaption, font: "font-instrumentserif", Box(x: x + m, y: 218, w: sideW, h: 240), size: 26, colour: ink, leading: 8)
                        let rightX = spreadBox.x + spreadBox.w + 18
                        b.shape(Box(x: rightX, y: 204, w: sideW, h: 3), ink)
                        let rightNote = voice.note(wide).map { "“\($0)”" } ?? spreadDay.map { "\($0.photoCount) frames on \($0.weekday)." } ?? facts.title
                        b.text(rightNote, font: "font-instrumentserif-italic", Box(x: rightX, y: 218, w: sideW, h: 260), size: 30, colour: charcoal, leading: 8)
                    }

                    let lowY = spreadBox.y + spreadBox.h + 28, lowH = H - 64 - lowY
                    for side in 0..<2 {
                        let sx = x + Double(side) * W
                        let half = (W - 2 * m - gutter) / 2
                        for c in 0..<2 {
                            let bx = sx + m + Double(c) * (half + gutter)
                            if let p = b.take(half / (lowH - 38), ahead: 4) {
                                b.photo(p, Box(x: bx, y: lowY, w: half, h: lowH - 38), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
                                let cap = [p.town, p.clock, voice.note(p)].compactMap { $0 }.prefix(2).joined(separator: " · ")
                                if !cap.isEmpty {
                                    b.line(cap, font: "font-instrumentserif-italic", Box(x: bx, y: lowY + lowH - 30, w: half, h: 26), colour: charcoal, align: "left", size: 22)
                                }
                            } else if side == 1 && c == 1 {
                                b.shape(Box(x: bx, y: lowY, w: half, h: 3), ink)
                                b.text(voice.note(wide) ?? facts.range ?? facts.title, font: "font-instrumentserif-italic", Box(x: bx, y: lowY + 18, w: half, h: lowH - 40), size: 36, colour: ink, leading: 8)
                            }
                        }
                    }
                    continue
                }
            }

            b.addSlide(newsprint, grain: 0.085)
            folio(&b, x, page)
            let next = b.queue.first!
            let day = b.newDay(next) ?? facts.day(next.day)

            let pageHead = nextHeadline(for: next, day: day, pageNum: page)
            b.line(pageHead, font: "font-playfairdisplay@800", Box(x: x + m, y: 92, w: W - 2 * m, h: 78), colour: ink, align: "left", size: 70)
            b.shape(Box(x: x + m, y: 178, w: W - 2 * m, h: 1.5), ink)

            let bodyTop = 198.0, bodyBottom = H - 64.0, bodyH = bodyBottom - bodyTop
            let leftCount = b.queue.count
            if leftCount >= 3 {
                let topH = bodyH * 0.56, botY = bodyTop + topH + 34, botH = bodyBottom - botY
                let flip = page % 2 == 0
                let bigX = flip ? x + m + colW + gutter : x + m
                let sideX = flip ? x + m : x + m + wideColW + gutter
                b.shape(Box(x: flip ? x + m + colW + gutter / 2 : x + m + wideColW + gutter / 2, y: bodyTop, w: 1.5, h: topH), "#8A857B")

                if let p1 = b.take(wideColW / (topH - 36), ahead: 4) {
                    b.photo(p1, Box(x: bigX, y: bodyTop, w: wideColW, h: topH - 36), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
                    let cap = [p1.town, p1.clock, voice.note(p1)].compactMap { $0 }.prefix(2).joined(separator: " · ")
                    b.line(cap, font: "font-instrumentserif-italic", Box(x: bigX, y: bodyTop + topH - 28, w: wideColW, h: 28), colour: charcoal, align: "left", size: 23)
                }
                if let p2 = b.take(colW / (topH * 0.66), ahead: 4) {
                    let p2H = topH * 0.66
                    b.photo(p2, Box(x: sideX, y: bodyTop, w: colW, h: p2H), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
                    let quote = voice.note(p2) ?? p2.town ?? day?.weekday ?? facts.title
                    let qTop = bodyTop + p2H + 14
                    b.shape(Box(x: sideX, y: qTop, w: colW, h: 2.5), ink)
                    b.text("“\(quote)”", font: "font-instrumentserif-italic", Box(x: sideX, y: qTop + 10, w: colW, h: 74), size: 32, colour: ink, leading: 4)
                    if let d = day {
                        b.text("\(d.photoCount) frames on \(d.weekday).", font: "font-instrumentserif", Box(x: sideX, y: qTop + 86, w: colW, h: 48), size: 23, colour: charcoal, leading: 4)
                    }
                    let foot = [p2.clock, day?.short].compactMap { $0 }.joined(separator: " · ").uppercased()
                    if !foot.isEmpty {
                        b.shape(Box(x: sideX, y: bodyTop + topH - 36, w: colW, h: 1), "#8A857B")
                        b.line(foot, font: "font-inter@600", Box(x: sideX, y: bodyTop + topH - 26, w: colW, h: 22), colour: muted, align: "left", size: 17, tracking: 1.5)
                    }
                }
                b.shape(Box(x: x + m, y: botY - 16, w: W - 2 * m, h: 1.5), ink)
                if leftCount >= 4, b.queue.count >= 2 {
                    let half = (W - 2 * m - gutter) / 2
                    for i in 0..<2 {
                        if let p = b.take(half / (botH - 34), ahead: 4) {
                            let bx = x + m + Double(i) * (half + gutter)
                            b.photo(p, Box(x: bx, y: botY, w: half, h: botH - 34), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
                            let cap = [p.town, p.clock].compactMap { $0 }.joined(separator: ", ")
                            b.line(cap, font: "font-instrumentserif-italic", Box(x: bx, y: botY + botH - 28, w: half, h: 26), colour: charcoal, align: "left", size: 22)
                        }
                    }
                } else if let p3 = b.take((W - 2 * m) / (botH - 34), ahead: 4) {
                    b.photo(p3, Box(x: x + m, y: botY, w: W - 2 * m, h: botH - 34), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
                    let cap = [p3.town, p3.clock, voice.note(p3)].compactMap { $0 }.prefix(2).joined(separator: " · ")
                    b.line(cap, font: "font-instrumentserif-italic", Box(x: x + m, y: botY + botH - 28, w: W - 2 * m, h: 26), colour: charcoal, align: "left", size: 22)
                }
            } else if leftCount == 2 {
                let half = (W - 2 * m - gutter) / 2
                let topH = bodyH * 0.62
                if let p1 = b.take(wideColW / topH, ahead: 3) {
                    b.photo(p1, Box(x: x + m, y: bodyTop, w: wideColW, h: topH), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
                }
                let sideX = x + m + wideColW + gutter
                b.shape(Box(x: sideX - gutter / 2, y: bodyTop, w: 1.5, h: topH), "#8A857B")
                var noteRows: [String] = []
                if let d = day { noteRows.append("\(d.weekday), \(d.short). \(d.photoCount) photos taken.") }
                if let a = StoryFacts.clock(day?.first), let z = StoryFacts.clock(day?.last), a != z { noteRows.append("First at \(a), last at \(z).") }
                if let line = voice.note(next) { noteRows.append("“\(line)”") }
                b.text(noteRows.joined(separator: "\n\n"), font: "font-instrumentserif", Box(x: sideX, y: bodyTop, w: colW, h: topH), size: 32, colour: ink, leading: 8)
                if let p2 = b.take((W - 2 * m) / (bodyH - topH - 58), ahead: 2) {
                    let py = bodyTop + topH + 26, ph = bodyBottom - py - 34
                    b.photo(p2, Box(x: x + m, y: py, w: W - 2 * m, h: ph), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
                    b.line([p2.town, p2.clock].compactMap { $0 }.joined(separator: " · "), font: "font-instrumentserif-italic", Box(x: x + m, y: py + ph + 8, w: half * 2, h: 26), colour: charcoal, align: "left", size: 22)
                }
            } else if let last = b.take((W - 2 * m) / (bodyH - 90), ahead: 1) {
                let ph = bodyH - 92
                b.photo(last, Box(x: x + m, y: bodyTop, w: W - 2 * m, h: ph), .init(mountColour: ink, border: 0.003, shadow: false, adjustments: bw))
                let cap = [last.town, day?.short, last.clock].compactMap { $0 }.joined(separator: " · ")
                b.line(cap.isEmpty ? facts.title : cap, font: "font-instrumentserif-italic", Box(x: x + m, y: bodyTop + ph + 16, w: W - 2 * m, h: 36), colour: charcoal, align: "left", size: 28)
                b.art("newsrule", Box(x: x + m, y: bodyBottom - 26, w: W - 2 * m, h: 22), tint: ink)
            }
        }

        // Continuous broadsheet rules and halftone margin band cross every swipe.
        if b.slides >= 2 {
            let fullW = Double(b.slides) * W
            b.shape(Box(x: 0, y: 12, w: fullW, h: 6), ink)
            b.art("halftoneband", Box(x: 0, y: H - 22, w: fullW, h: 22), tint: ink, opacity: 0.55)
            // Symmetric fold tab sitting cleanly between slides in the bottom margin (never touching photos or text).
            let tabW = 240.0, tabH = 30.0
            let foldBox = Box(x: W - tabW / 2, y: H - 44, w: tabW, h: tabH)
            if b.isClear(foldBox) {
                b.art("teartab", foldBox, text: "PAGE 1|PAGE 2", tint: ink, counts: true)
            }
        }
    }

    /// Two spot colours on off-white uncoated stock, big overprinting circles and blocks across swipes, bold grotesque type.
    static let riso = CarouselStyle(id: "riso", name: "Riso", tone: .bold,
        blurb: "Two spot colours on off-white: bold grotesque type and big overprinting circles and blocks across swipes.",
        suits: { 0.72 + 0.14 * min(1, Double($0.photos.count) / 16) }) { b in
        var voice = StyleVoice(b.story.facts)
        let W = b.W, H = b.H, facts = b.story.facts
        let paper = "ground:paper:F4EFE6"
        // Curated two-drum risograph spot ink pairs; multiply blend creates an authentic third overprint tone.
        let pairs: [(String, String)] = [
            ("#F15025", "#1B4FE0"),
            ("#E63946", "#0F7B6C"),
            ("#E8367A", "#1D4ED8"),
        ]
        let (inkA, inkB) = pairs[Int(b.rng.next() % UInt64(pairs.count))]
        let photoTone = PhotoAdjustments(contrast: 0.14, saturation: -0.18, filmLook: 0.42)

        let total = b.queue.count
        let slides: Int
        if total <= 1 { slides = 1 }
        else if total <= 5 { slides = 2 }
        else { slides = max(2, min(15, Int(ceil(Double(total - 2) / 2.6)) + 1)) }
        for _ in 0..<slides { b.addSlide(paper, grain: 0.055) }

        // Track where each cross-swipe circle/block sits vertically so display text always takes the opposite clean band.
        // `seamLow[seam]` is true when the big shapes at `seam` occupy the lower half of the slide.
        var seamLow: [Int: Bool] = [:]
        if slides == 1 {
            b.art("risocircle", Box(x: W - 360, y: -110, w: 520, h: 520), tint: inkA, opacity: 0.88, blend: "multiply")
            b.art("risoblock", Box(x: -70, y: H - 360, w: 460, h: 420), text: "pill", tint: inkB, opacity: 0.86, blend: "multiply")
        } else {
            b.art("risoblock", Box(x: -60, y: H - 380, w: 360, h: 440), text: "arch", tint: inkB, opacity: 0.86, blend: "multiply")
            for seam in 1..<slides {
                let sx = Double(seam) * W
                let low = seam % 2 == 0
                seamLow[seam] = low
                if seam % 2 == 1 {
                    // Upper-band spot circle + overlapping pill crossing the swipe.
                    let d = 520.0, cy = 110.0
                    b.art("risocircle", Box(x: sx - d * 0.5, y: cy, w: d, h: d), tint: inkA, opacity: 0.88, blend: "multiply")
                    b.art("risoblock", Box(x: sx - 160, y: cy + d * 0.56, w: 460, h: 195), text: "pill", tint: inkB, opacity: 0.84, blend: "multiply")
                } else {
                    // Lower-band wide geometric block + kissing circle crossing the swipe.
                    let bh = 280.0, by = H - bh - 120
                    b.art("risoblock", Box(x: sx - 320, y: by, w: 660, h: bh), tint: inkB, opacity: 0.86, blend: "multiply")
                    b.art("risocircle", Box(x: sx - 120, y: by - 140, w: 360, h: 360), tint: inkA, opacity: 0.88, blend: "multiply")
                }
            }
            let endX = Double(slides) * W
            b.art("risocircle", Box(x: endX - 240, y: 120, w: 380, h: 380), tint: inkA, opacity: 0.86, blend: "multiply")
        }

        // Registration crosshairs in slide corners.
        for s in 0..<slides {
            let sx = Double(s) * W
            b.art("regmark", Box(x: sx + 26, y: 26, w: 34, h: 34), tint: s % 2 == 0 ? inkB : inkA, opacity: 0.7)
            b.art("regmark", Box(x: sx + W - 60, y: H - 60, w: 34, h: 34), tint: s % 2 == 0 ? inkA : inkB, opacity: 0.7)
        }

        func risoPhoto(_ b: inout Board, _ p: StylePhoto, _ box: Box, back: String, circle: Bool = false) {
            if circle {
                b.art("risocircle", Box(x: box.x + 14, y: box.y + 14, w: box.w, h: box.h), tint: back, opacity: 0.9, blend: "multiply")
                b.photo(p, box, .init(shadow: false, mask: .circle, adjustments: photoTone))
            } else {
                b.shape(Box(x: box.x + 14, y: box.y + 14, w: box.w, h: box.h), back)
                b.photo(p, box, .init(shadow: false, adjustments: photoTone))
            }
        }

        // Cover slide: bold grotesque title on clean off-white upper left + 1 or 2 photos.
        let m = 64.0
        b.line(facts.title.uppercased(), font: "font-montserrat@900", Box(x: m, y: 74, w: W - 2 * m, h: 162), colour: inkB, align: "left", size: 158, role: "title")
        let subMeta = [facts.range?.uppercased(), "\(max(facts.rollCount, b.story.photos.count)) FRAMES"].compactMap { $0 }.joined(separator: "   ·   ")
        b.line(subMeta, font: "font-jetbrainsmono@700", Box(x: m + 4, y: 242, w: W - 2 * m, h: 34), colour: inkA, align: "left", size: 24, tracking: 2)

        let coverTop = 304.0, coverH = H - coverTop - 96
        if total >= 3 {
            let p1W = 580.0, p1H = min(coverH - 20, p1W / 0.78)
            if let p1 = b.take(p1W / p1H, ahead: 1) {
                risoPhoto(&b, p1, Box(x: m, y: coverTop, w: p1W, h: p1H), back: inkA)
                _ = b.newDay(p1)
            }
            let circ = 350.0
            if let p2 = b.take(1.0, ahead: 4) {
                risoPhoto(&b, p2, Box(x: W - m - circ, y: H - 96 - circ, w: circ, h: circ), back: inkB, circle: true)
            }
            // Crisp date stamp tucked neatly above the circle photo directly on the uncoated paper stock.
            let badgeText = facts.shortMonth?.uppercased() ?? "01"
            let badgeBox = Box(x: m + p1W + 24, y: H - 96 - circ - 82, w: W - m - (m + p1W + 24), h: 56)
            if b.isClear(badgeBox) {
                b.line(badgeText, font: "font-unbounded@800", badgeBox, colour: inkB, align: "right", size: 48)
            }
        } else if let p1 = b.take((W - 2 * m) / coverH, ahead: 1) {
            risoPhoto(&b, p1, Box(x: m, y: coverTop, w: W - 2 * m, h: coverH), back: inkA)
            _ = b.newDay(p1)
        }

        // Interior slides: 2–3 photos per slide with grotesque display type always placed on clean off-white paper.
        var usedLabels: Set<String> = [facts.title.uppercased()]
        for slide in 1..<slides {
            let x = Double(slide) * W
            let remaining = b.queue.count
            guard remaining > 0 else { break }
            let slotsLeft = slides - slide
            let target = max(1, min(3, Int(ceil(Double(remaining) / Double(max(1, slotsLeft))))))
            let primary = slide % 2 == 1 ? inkA : inkB
            let secondary = slide % 2 == 1 ? inkB : inkA
            let peek = b.queue.first!
            let openedDay = b.newDay(peek)
            let day = openedDay ?? facts.day(peek.day)

            let folio = String(format: "%02d / %02d", slide + 1, slides)
            b.line(folio, font: "font-jetbrainsmono@700", Box(x: x + m, y: 44, w: 220, h: 30), colour: primary, align: "left", size: 22, tracking: 2)
            let rightMeta = [peek.town ?? day?.town, day?.short].compactMap { $0 }.joined(separator: " · ").uppercased()
            if !rightMeta.isEmpty {
                b.line(rightMeta, font: "font-jetbrainsmono@600", Box(x: x + W - m - 520, y: 44, w: 520, h: 30), colour: secondary, align: "right", size: 22, tracking: 1.5)
            }

            let top = 104.0, bottom = H - 84.0, bodyH = bottom - top
            // Choose the side of the lower band that is FREE of the big seam circle/block so type is 100% crisp.
            let leftLowBusy = seamLow[slide] == true
            let rightLowBusy = seamLow[slide + 1] == true

            // Pick a fresh display label so we never repeat "DAY 1" on consecutive slides.
            let displayLabel: String
            if let d = openedDay {
                displayLabel = "DAY \(d.number)"
            } else {
                let options = [voice.note(peek)?.uppercased(), peek.town?.uppercased(), day?.weekday.uppercased(), day?.short.uppercased()]
                if let fresh = options.compactMap({ $0 }).first(where: { !usedLabels.contains($0) }) {
                    usedLabels.insert(fresh)
                    displayLabel = fresh
                } else {
                    displayLabel = String(format: "NO. %02d", slide + 1)
                }
            }

            if target >= 3, remaining >= 3 {
                // Three-photo riso poster: put the shorter tall photo + lower label on whichever side is clear of low shapes.
                let labelOnRight = leftLowBusy && !rightLowBusy
                let gap = 34.0, tallW = 520.0, sideW = W - 2 * m - tallW - gap
                let tallX = labelOnRight ? x + W - m - tallW : x + m
                let sideX = labelOnRight ? x + m : x + m + tallW + gap
                let tallH = bodyH * 0.78
                if let p1 = b.take(tallW / tallH, ahead: 4) {
                    risoPhoto(&b, p1, Box(x: tallX, y: top, w: tallW, h: tallH), back: primary)
                }
                let smH = (bodyH - gap) / 2
                if let p2 = b.take(sideW / smH, ahead: 4) {
                    risoPhoto(&b, p2, Box(x: sideX, y: top, w: sideW, h: smH), back: secondary)
                }
                if let p3 = b.take(sideW / smH, ahead: 4) {
                    let useCircle = slide % 3 == 2 && sideW <= smH + 20
                    let side = min(sideW, smH)
                    let box = useCircle ? Box(x: sideX + (sideW - side) / 2, y: top + smH + gap + (smH - side) / 2, w: side, h: side)
                                        : Box(x: sideX, y: top + smH + gap, w: sideW, h: smH)
                    risoPhoto(&b, p3, box, back: primary, circle: useCircle)
                }
                let wordBox = Box(x: tallX, y: top + tallH + 38, w: tallW, h: bodyH - tallH - 46)
                if b.isClear(wordBox) {
                    b.line(displayLabel, font: "font-unbounded@800", wordBox, colour: secondary, align: labelOnRight ? "right" : "left", size: 76)
                }
            } else if target == 2, remaining >= 2 {
                // Two-photo Swiss poster: place the text column on whichever lower half is clear of cross-swipe shapes.
                let textOnLeft = rightLowBusy || (!leftLowBusy && slide % 2 == 1)
                let topH = bodyH * 0.48
                if let p1 = b.take((W - 2 * m) / topH, ahead: 4) {
                    risoPhoto(&b, p1, Box(x: x + m, y: top, w: W - 2 * m, h: topH), back: primary)
                }
                let lowTop = top + topH + 46, lowH = bottom - lowTop
                let subW = min(500.0, lowH * 1.05)
                let subX = textOnLeft ? x + W - m - subW : x + m
                if let p2 = b.take(subW / lowH, ahead: 4) {
                    risoPhoto(&b, p2, Box(x: subX, y: lowTop, w: subW, h: lowH), back: secondary)
                }
                let textX = textOnLeft ? x + m : x + m + subW + 34
                let textW = W - 2 * m - subW - 34
                let align = textOnLeft ? "left" : "right"
                let textBox = Box(x: textX, y: lowTop + 14, w: textW, h: lowH - 186)
                if b.isClear(textBox) {
                    b.text(displayLabel, font: "font-montserrat@900", textBox, size: 78, colour: primary, align: align, leading: 2)
                }
                let subHead = day.map { "\($0.photoCount) FRAMES" } ?? (peek.town ?? facts.title).uppercased()
                let subBox = Box(x: textX, y: bottom - 156, w: textW, h: 36)
                if b.isClear(subBox) {
                    b.line(subHead, font: "font-unbounded@700", subBox, colour: secondary, align: align, size: 28)
                }
                let ruleY = bottom - 104
                b.shape(Box(x: textOnLeft ? textX : textX + textW - 140, y: ruleY, w: 140, h: 6), secondary)
                let stamp = [peek.clock, day?.short].compactMap { $0 }.joined(separator: "  ·  ").uppercased()
                if !stamp.isEmpty {
                    let sBox = Box(x: textX, y: ruleY + 22, w: textW, h: 32)
                    if b.isClear(sBox) {
                        b.line(stamp, font: "font-jetbrainsmono@700", sBox, colour: secondary, align: align, size: 22, tracking: 2)
                    }
                }
                let placeLine = (peek.town ?? day?.town ?? facts.title).uppercased()
                let pBox = Box(x: textX, y: ruleY + 58, w: textW, h: 28)
                if b.isClear(pBox) {
                    b.line(placeLine, font: "font-jetbrainsmono@600", pBox, colour: primary, align: align, size: 20, tracking: 2)
                }
            } else if let p1 = b.take((W - 2 * m) / (bodyH * 0.78), ahead: 2) {
                let ph = bodyH * 0.76
                risoPhoto(&b, p1, Box(x: x + m, y: top, w: W - 2 * m, h: ph), back: primary)
                let cBox = Box(x: x + m, y: top + ph + 44, w: W - 2 * m, h: bodyH - ph - 52)
                if b.isClear(cBox) {
                    b.line(displayLabel, font: "font-unbounded@800", cBox, colour: secondary, align: "left", size: 88)
                }
            }
        }
    }
}
