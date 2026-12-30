import Foundation

/// One photo as a style sees it.
public struct StylePhoto: Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, Codable { case people, place, detail }
    public let id: AssetID
    /// Width over height.
    public let aspect: Double
    public let pixelWidth: Int, pixelHeight: Int
    public let features: PhotoFeatures?
    public let strength: Double
    public let kind: Kind
    /// "2026:05:29 17:46:15", the camera's own clock.
    public let local: String?
    public let town: String?
    /// 1-based day of the story, when the photo has a date.
    public let day: Int?
    /// Only for putting photos in order: a saved image has a date, but not one worth printing.
    var stamp: String?
    var when: String { local ?? stamp ?? "9" }

    public var isWide: Bool { aspect > 1.1 }
    public var faces: [FaceRegion] { features?.faces ?? [] }
    /// "5:46 pm"
    public var clock: String? { StoryFacts.clock(local) }
}

/// True things about the roll that a style may print. Styles never invent a place, a date or a story.
public struct StoryFacts: Sendable, Equatable, Codable {
    public struct Day: Sendable, Equatable, Codable {
        public let number: Int
        /// "2026:05:29"
        public let date: String
        public let town: String?
        public let photoCount: Int
        /// The first and last photo of the day, camera clock.
        public let first: String?, last: String?
        public var weekday: String { StoryFacts.format(date, "EEEE") }
        /// "29 May"
        public var short: String { StoryFacts.format(date, "d MMM") }
    }
    /// "Lisbon", "Munnar & Kochi", "Kerala": the name people would use for the trip. Never the country they live
    /// in, which tells their friends nothing. Nil without locations.
    public let place: String?
    public let country: String?
    public let towns: [String]
    public let days: [Day]
    public let rollCount: Int
    /// Kilometres between the furthest apart photos, when it is worth saying.
    public let span: Int?

    /// "May 2026", or "May – June 2026".
    public var month: String? {
        guard let first = days.first?.date, let last = days.last?.date else { return nil }
        let a = Self.format(first, "MMMM"), b = Self.format(last, "MMMM"), year = Self.format(last, "yyyy")
        // Under a title that already names the month, the year is all that is left to say.
        if let headline, headline.contains(b) || headline == year { return headline == year ? nil : year }
        return a == b ? "\(a) \(year)" : "\(a) – \(b) \(year)"
    }
    /// "May ’26"
    public var shortMonth: String? { days.first.map { Self.format($0.date, "MMM ''yy").replacingOccurrences(of: "'", with: "’") } }
    /// "29 May – 2 June"
    public var range: String? {
        guard let first = days.first, let last = days.last else { return nil }
        return first == last ? first.short : "\(first.short) – \(last.short)"
    }
    /// The words this look opens with. Each look is given its own, so ten covers do not all say the same thing.
    var headline: String?
    /// Varies wording between looks and between remixes.
    var seed: UInt64 = 0
    /// The words for a cover.
    public var title: String { headline ?? titles[0] }
    /// Every true thing a cover could say, the place first when there is one worth naming.
    public var titles: [String] {
        var out: [String] = []
        if let place { out.append(place) }
        if isRun {
            let words = ["Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"]
            out.append(days.count <= 10 ? "\(words[days.count - 2]) days" : "\(days.count) days")
        } else if days.count == 1, let day = days.first {
            // "Saturday night" only when all of it was at night.
            let part = Self.daypart(day.first) == Self.daypart(day.last) ? Self.daypart(day.first) : nil
            out.append([day.weekday, part].compactMap { $0 }.joined(separator: " "))
        }
        if let first = days.first, let last = days.last {
            let month = Self.format(first.date, "MMMM")
            if month == Self.format(last.date, "MMMM") {
                if let place, place.count + month.count <= 13 { out.append("\(place) in \(month)") }
                out.append(month)
            } else if out.isEmpty { out.append(Self.format(last.date, "yyyy")) }
        }
        return out.isEmpty ? ["Photo dump"] : out
    }
    /// "4 days" for a trip, unless the title already says so; the weekday for a single day.
    var dayCount: String? {
        if isRun { return title.hasSuffix("days") ? nil : "\(days.count) days" }
        return days.count == 1 && !title.contains(days[0].weekday) ? days[0].weekday : nil
    }
    /// Days that follow one another, give or take one without a photo: a trip, not a month of odds and ends.
    var isRun: Bool {
        guard days.count > 1, let a = days.first.flatMap({ Self.parse($0.date) }), let b = days.last.flatMap({ Self.parse($0.date) }) else { return false }
        return Int((b.timeIntervalSince(a) / 86_400).rounded()) + 1 <= days.count + 1
    }
    /// "morning", "evening": the part of the day on the camera's clock, when there is an ordinary word for it.
    static func daypart(_ local: String?) -> String? {
        guard let local, local.count >= 13, let hour = Int(local.dropFirst(11).prefix(2)) else { return nil }
        switch hour { case 5..<12: return "morning"; case 12..<17: return "afternoon"; case 17..<20: return "evening"; case 20...23: return "night"; default: return nil }
    }
    public func day(_ number: Int?) -> Day? { days.first { $0.number == number } }

    static func parse(_ local: String) -> Date? {
        let digits = local.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard digits.count >= 3 else { return nil }
        var c = DateComponents()
        c.calendar = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")
        c.year = digits[0]; c.month = digits[1]; c.day = digits[2]
        if digits.count >= 5 { c.hour = digits[3]; c.minute = digits[4] }
        return c.date
    }
    static func format(_ local: String, _ pattern: String) -> String {
        guard let date = parse(local) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = pattern
        return f.string(from: date)
    }
    static func clock(_ local: String?) -> String? {
        guard let local, local.count >= 16 else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "h:mm a"
        f.amSymbol = "am"; f.pmSymbol = "pm"
        return parse(local).map(f.string(from:))
    }
}

/// The photos of one carousel in order, cover first and closer last, with what is true about them.
public struct StyleStory: Sendable, Codable {
    /// Where a run keeps it. It holds town names, never coordinates.
    public static let file = "styles/story.json"
    public var photos: [StylePhoto]
    /// Good photos that did not make the story. Looks may borrow a face or a cut-out person from them.
    public var bench: [StylePhoto] = []
    public var facts: StoryFacts
    public var seed: UInt64
    public var aspect: CarouselAspect
    /// Photos go on the page strictly in order, whatever fits best.
    public var keepOrder = false
    /// Every photo must appear.
    public var isExact = false
    /// Photos somebody chose by hand among many. Every look has to show them.
    public var required: Set<AssetID>?
    /// What a layout may not leave out.
    var needed: Set<AssetID> { isExact ? Set(photos.map(\.id)) : required ?? [] }
    /// Pairs that show the same scene, as "id|id" in order.
    public var alike: Set<String>?
    func areAlike(_ a: AssetID, _ b: AssetID) -> Bool { (alike ?? []).contains(a < b ? "\(a.rawValue)|\(b.rawValue)" : "\(b.rawValue)|\(a.rawValue)") }
    /// Photos strong enough to open on, best first. Each look opens on a different one.
    public var covers: [AssetID] = []
    public init(photos: [StylePhoto], facts: StoryFacts, seed: UInt64, aspect: CarouselAspect) {
        self.photos = photos; self.facts = facts; self.seed = seed; self.aspect = aspect
    }

    /// Moves a photo to the front and puts the old opener back where the camera took it.
    mutating func open(on id: AssetID) {
        guard photos.first?.id != id, let index = photos.firstIndex(where: { $0.id == id }), index < photos.count - 1 else { return }
        let opener = photos.remove(at: index), old = photos.removeFirst()
        let place = photos.dropLast().firstIndex { $0.when > old.when } ?? max(0, photos.count - 1)
        photos.insert(old, at: place); photos.insert(opener, at: 0)
    }

    /// The same story told with at most `count` photos. The cover and the closer stay, and so does the last photo
    /// of any day; the weakest of the rest go. A tight post beats a complete one.
    func trimmed(to count: Int) -> StyleStory {
        guard !isExact, photos.count > count, count > 2 else { return self }
        var out = self
        while out.photos.count > count {
            let perDay = Dictionary(grouping: out.photos, by: \.day).mapValues(\.count)
            let middle = out.photos.indices.dropFirst().dropLast().filter { !out.needed.contains(out.photos[$0].id) }
            guard let weakest = middle.min(by: { a, b in
                func keep(_ i: Int) -> Double { out.photos[i].strength + (perDay[out.photos[i].day] == 1 ? 0.5 : 0) + (out.photos[i].kind == .detail ? 0.08 : 0) }
                return keep(a) < keep(b)
            }) else { break }
            let gone = out.photos.remove(at: weakest)
            if gone.kind == .people { out.bench.insert(gone, at: 0) }
        }
        return out
    }
}

public enum StyleStoryBuilder {
    public struct Request: Sendable {
        public var photos: [PhotoRecord]
        public var features: [AssetID: PhotoFeatures]
        /// Best first, one frame per moment.
        public var ranked: [RankedCandidate]
        public var aspect: CarouselAspect
        /// How many photos the styles may draw on. The densest styles use all of them.
        public var limit = 26
        /// Use every ranked photo, in this order; nothing is chosen or left out.
        public var exact: [AssetID]?
        /// Photos chosen by hand: always in, whatever kind of image they are and however good.
        public var required: Set<AssetID> = []
        /// The order given is the order wanted.
        public var keepOrder = false
        /// A cover the planner already picked.
        public var cover: AssetID?
        /// Photos the planner picked, which outrank the rest.
        public var preferred: Set<AssetID> = []
        public var seed: UInt64 = 1
        /// The country the user lives in, in English. It is never printed.
        public var homeCountry: String? = Locale.current.region.flatMap { Locale(identifier: "en_US").localizedString(forRegionCode: $0.identifier) }
        public init(photos: [PhotoRecord], features: [AssetID: PhotoFeatures], ranked: [RankedCandidate], aspect: CarouselAspect) {
            self.photos = photos; self.features = features; self.ranked = ranked; self.aspect = aspect
        }
    }

    public static func build(_ request: Request, distance: (AssetID, AssetID) -> Double?) -> StyleStory {
        let records = Dictionary(request.photos.map { ($0.assetID, $0) }, uniquingKeysWith: { a, _ in a })
        var request = request
        // Dates and places come from photos somebody took. A saved image only knows when it was saved.
        let kept = request.exact == nil ? PhotoSieve.keep(request.photos, features: request.features, required: request.required) : request.photos
        if request.exact == nil {
            let ids = Set(kept.map(\.assetID)), left = request.ranked.filter { ids.contains($0.assetID) }
            if !left.isEmpty { request.ranked = left; request.photos = kept }
        }
        let chosen: [AssetID] = request.exact ?? select(request, records: records, distance: distance)
        let chosenSet = Set(chosen)
        // Facts cover the days the carousel shows, counted over the whole roll.
        let shownDays = Set(chosen.compactMap { records[$0].flatMap(taken).map { String($0.prefix(10)) } })
        var towns: [AssetID: PlaceIndex.Place] = [:]
        for photo in request.photos {
            if let point = photo.metadata.location { towns[photo.assetID] = PlaceIndex.shared.place(near: point) }
        }
        towns = PlaceIndex.folded(towns)
        let dated = chosen.filter { records[$0].flatMap(taken) != nil }.count
        // One dated photo among many without does not date the rest.
        let facts = facts(dated * 2 >= chosen.count ? request.photos : [], shownDays: shownDays, places: towns, shown: chosenSet, home: request.homeCountry)
        let strengths = Dictionary(request.ranked.map { ($0.assetID, strength($0)) }, uniquingKeysWith: { a, _ in a })
        func photo(_ id: AssetID) -> StylePhoto? {
            guard let r = records[id] else { return nil }
            let local = taken(r), date = local.map { String($0.prefix(10)) }
            return StylePhoto(id: id, aspect: Double(r.pixelWidth) / Double(max(1, r.pixelHeight)),
                              pixelWidth: r.pixelWidth, pixelHeight: r.pixelHeight, features: request.features[id],
                              strength: strengths[id] ?? 0.5, kind: kind(request.features[id]),
                              local: local, town: towns[id]?.town,
                              day: facts.days.first { $0.date == date }?.number, stamp: r.metadata.localDateTime)
        }
        var photos = chosen.compactMap(photo)
        var covers: [AssetID] = []
        if !request.keepOrder { (photos, covers) = order(photos, cover: request.cover, aspect: request.aspect) }
        var story = StyleStory(photos: photos, facts: facts, seed: request.seed, aspect: request.aspect)
        story.keepOrder = request.keepOrder
        story.covers = covers
        story.isExact = request.exact != nil
        story.required = request.required.intersection(chosen)
        if request.exact == nil {
            // Nothing that looks like a photo already shown, and only people: that is all the bench is for.
            for candidate in request.ranked where story.bench.count < 30 && !chosenSet.contains(candidate.assetID) {
                guard usable(candidate, request.features[candidate.assetID], records[candidate.assetID]),
                      let p = photo(candidate.assetID), p.kind == .people,
                      !(chosen + story.bench.map(\.id)).contains(where: { (distance(p.id, $0) ?? 1) < 0.35 }) else { continue }
                story.bench.append(p)
            }
        }
        var alike: Set<String> = []
        let everyone = (story.photos + story.bench).map(\.id).sorted()
        for (place, a) in everyone.enumerated() { for b in everyone[(place + 1)...] where (distance(a, b) ?? 1) < 0.5 { alike.insert("\(a.rawValue)|\(b.rawValue)") } }
        story.alike = alike
        return story
    }
    /// When it was taken, if the camera said so.
    private static func taken(_ p: PhotoRecord) -> String? { PhotoSieve.isOwn(p) ? p.metadata.localDateTime : nil }

    // MARK: - Choosing

    static func strength(_ r: RankedCandidate) -> Double {
        var s = r.effectiveScore
        if let t = r.triage { s += 0.08 * Double(t.strength - 3) + (t.people == "good" ? 0.05 : 0) - (t.safety.isEmpty ? 0 : 0.2) }
        return s
    }

    static func kind(_ f: PhotoFeatures?) -> StylePhoto.Kind {
        guard let f else { return .place }
        if f.faces.contains(where: { $0.box.height >= 0.045 }) || f.humans.contains(where: { $0.height >= 0.3 }) { return .people }
        let detail = ["food", "dessert", "drink", "coffee", "plate", "tableware", "sign", "flower", "utensil", "cup", "fruit", "animal"]
        if f.labels.prefix(6).contains(where: { l in detail.contains { l.identifier.contains($0) } }) { return .detail }
        return .place
    }

    private static func allowed(_ r: RankedCandidate, _ f: PhotoFeatures?, _ p: PhotoRecord?) -> Bool {
        p.map { PhotoSieve.isPicture($0, f) } == true && r.triage?.safety.contains("sensitive") != true
    }
    private static func usable(_ r: RankedCandidate, _ f: PhotoFeatures?, _ p: PhotoRecord?) -> Bool {
        guard allowed(r, f, p), r.triage?.peopleComeOutBadly != true else { return false }
        // Somebody fills the picture and their face is not in it.
        if let f, f.faces.isEmpty, f.humans.contains(where: { $0.width * $0.height > 0.35 }) { return false }
        return !CandidateRanker.isWeakTriageCandidate(r)
    }

    /// Best first, each new photo paying for how much it looks like one already in. People, places and
    /// details are kept in balance so a style has something wide to run under and something small to pin on top.
    static func select(_ q: Request, records: [AssetID: PhotoRecord], distance: (AssetID, AssetID) -> Double?) -> [AssetID] {
        var pool = q.ranked.filter { usable($0, q.features[$0.assetID], records[$0.assetID]) }
        // Too few good ones: take weaker photos of the same kind, but never what should not be there at all.
        if pool.count < 8 { pool = q.ranked.filter { allowed($0, q.features[$0.assetID], records[$0.assetID]) } }
        if pool.isEmpty { pool = q.ranked }
        let dated = Dictionary(grouping: pool) { records[$0.assetID]?.metadata.localDateTime.map { String($0.prefix(10)) } ?? "" }
        var picked = records.keys.filter(q.required.contains).sorted(), counts: [StylePhoto.Kind: Int] = [:], perDay: [String: Int] = [:]
        for id in picked {
            counts[kind(q.features[id]), default: 0] += 1
            perDay[records[id]?.metadata.localDateTime.map { String($0.prefix(10)) } ?? "", default: 0] += 1
        }
        var left = pool.filter { !q.required.contains($0.assetID) }
        // A nudge from the seed. Clear winners still win; near ties fall differently in each new edit.
        var rng = SeededRandom(seed: q.seed)
        let nudge = Dictionary(uniqueKeysWithValues: pool.map { ($0.assetID, rng.range(0, 0.07)) })
        while picked.count < q.limit, !left.isEmpty {
            func cost(_ r: RankedCandidate) -> Double {
                let near = picked.compactMap { distance(r.assetID, $0) }.min() ?? 1
                let k = kind(q.features[r.assetID])
                let share = Double(counts[k, default: 0] + 1) / Double(picked.count + 1)
                let ceiling = k == .people ? 0.62 : k == .place ? 0.4 : 0.25
                let day = records[r.assetID]?.metadata.localDateTime.map { String($0.prefix(10)) } ?? ""
                let fair = Double(dated[day]?.count ?? 1) / Double(max(1, pool.count))
                let dayShare = Double(perDay[day, default: 0] + 1) / Double(picked.count + 1)
                return 1.2 * max(0, 0.75 - near) + 0.8 * max(0, share - ceiling) + 0.35 * max(0, dayShare - max(fair, 0.25))
            }
            let best = left.indices.max { a, b in
                func value(_ i: Int) -> Double {
                    strength(left[i]) + (nudge[left[i].assetID] ?? 0) + (q.preferred.contains(left[i].assetID) ? 0.18 : 0) - cost(left[i])
                }
                return value(a) == value(b) ? left[a].assetID > left[b].assetID : value(a) < value(b)
            }!
            let r = left.remove(at: best)
            // A near copy of a photo already in never helps, however good it is.
            // Two views of one building are nearer to a copy than two photos of the same people.
            let copy = kind(q.features[r.assetID]) == .people ? 0.28 : 0.42
            if picked.contains(where: { (distance(r.assetID, $0) ?? 1) < copy }) { continue }
            picked.append(r.assetID)
            counts[kind(q.features[r.assetID]), default: 0] += 1
            perDay[records[r.assetID]?.metadata.localDateTime.map { String($0.prefix(10)) } ?? "", default: 0] += 1
        }
        return picked
    }

    /// Capture order, with the strongest frame that fills a slide pulled to the front and a frame that
    /// breathes left for the end.
    static func order(_ photos: [StylePhoto], cover: AssetID?, aspect: CarouselAspect) -> ([StylePhoto], [AssetID]) {
        guard photos.count > 2 else { return (photos, photos.map(\.id)) }
        let box = Double(aspect.exportWidth) / Double(aspect.exportHeight)
        // Unless the roll is all landscapes: then a landscape it is, and every look hangs it whole.
        let picky = photos.filter { Board.shapes($0).contains(box) }.count >= 4
        func coverValue(_ p: StylePhoto) -> Double {
            var v = p.strength
            let crop = CropPlanner.cover(imageAspect: p.aspect, boxAspect: box, features: p.features)
            if !CropPlanner.facesFit(p.features, crop: crop) { v -= 0.6 }
            // A cover fills the screen. One that cannot without losing its sides belongs inside.
            if picky, !Board.shapes(p).contains(box) { v -= 0.45 }
            let largest = p.faces.map(\.box.height).max() ?? 0
            v += p.kind == .people ? (largest > 0.05 && largest < 0.3 ? 0.18 : 0) : 0
            if p.faces.count > 4 { v -= 0.2 }
            if p.id == cover { v += 1 }
            return v
        }
        let first = photos.max { coverValue($0) == coverValue($1) ? $0.id > $1.id : coverValue($0) < coverValue($1) }!
        var rest = photos.filter { $0.id != first.id }.sorted {
            $0.when == $1.when ? $0.id < $1.id : $0.when < $1.when
        }
        let tail = rest.suffix(max(3, rest.count / 4))
        if let last = tail.filter({ $0.kind == .place }).max(by: { $0.strength < $1.strength }) {
            rest.removeAll { $0.id == last.id }; rest.append(last)
        }
        // Good openers only: within reach of the best once the planner's own pick is set aside.
        var values: [(id: AssetID, value: Double)] = photos.map { p in (id: p.id, value: coverValue(p) - (p.id == cover ? 1.0 : 0.0)) }
        values.sort { a, b in a.value == b.value ? a.id < b.id : a.value > b.value }
        // An opener has to stop a thumb: close to the best, not a murky frame, and somebody's face if it is of people.
        let dull = Set(photos.filter { p in
            (p.features?.meanLuminance ?? 0.5) < 0.24 || (picky && !Board.shapes(p).contains(box)) || (p.kind == .people && !p.faces.contains { $0.box.height > 0.05 }) || p.kind == .detail
        }.map(\.id))
        let floor = values[0].value - 0.2, closer = rest.last?.id
        var near: [AssetID] = []
        for one in values where one.value > floor && !dull.contains(one.id) && one.id != first.id && one.id != closer && near.count < 5 { near.append(one.id) }
        return ([first] + rest, [first.id] + near)
    }

    // MARK: - Facts

    static func facts(_ photos: [PhotoRecord], shownDays: Set<String>, places: [AssetID: PlaceIndex.Place],
                      shown: Set<AssetID>, home: String?) -> StoryFacts {
        let byDay = Dictionary(grouping: photos.filter { !$0.metadata.isScreenshot && taken($0) != nil }) {
            String($0.metadata.localDateTime!.prefix(10))
        }.filter { shownDays.contains($0.key) }
        func common<T: Hashable & Comparable>(_ values: [T]) -> T? {
            Dictionary(grouping: values, by: { $0 }).max { $0.value.count == $1.value.count ? $0.key > $1.key : $0.value.count < $1.value.count }?.key
        }
        let days = byDay.keys.sorted().enumerated().map { offset, date -> StoryFacts.Day in
            let group = byDay[date]!
            let times = group.compactMap(\.metadata.localDateTime).sorted()
            return StoryFacts.Day(number: offset + 1, date: date, town: common(group.compactMap { places[$0.assetID]?.town }),
                                  photoCount: group.count, first: times.first, last: times.last)
        }
        let used = photos.filter { shown.contains($0.assetID) }
        let seen = used.compactMap { places[$0.assetID] }
        var place: String?, country: String?
        if !seen.isEmpty {
            func covers(_ key: KeyPath<PlaceIndex.Place, String>, _ share: Double) -> String? {
                guard let name = common(seen.map { $0[keyPath: key] }), !name.isEmpty,
                      Double(seen.filter { $0[keyPath: key] == name }.count) >= share * Double(seen.count) else { return nil }
                return name
            }
            // Someone at home does not need telling which country they are in.
            country = covers(\.country, 0.8).flatMap { $0 == home ? nil : $0 }
            // The town that holds most of it, two towns that share it, the region, and abroad the country.
            var tally: [String: Int] = [:]
            for one in seen { tally[one.town, default: 0] += 1 }
            let byTown = tally.keys.sorted { (a: String, b: String) -> Bool in tally[a]! == tally[b]! ? a < b : tally[a]! > tally[b]! }
            var pair: String?
            if byTown.count > 1, Double(tally[byTown[0]]! + tally[byTown[1]]!) >= 0.75 * Double(seen.count) {
                let both = "\(byTown[0]) & \(byTown[1])"
                if both.count <= 18 { pair = both }
            }
            place = covers(\.town, 0.55) ?? pair ?? covers(\.region, 0.8) ?? country
        }
        var towns: [String] = []
        for photo in used.sorted(by: { ($0.metadata.localDateTime ?? "9") < ($1.metadata.localDateTime ?? "9") }) {
            if let town = places[photo.assetID]?.town, !towns.contains(town) { towns.append(town) }
        }
        let points = used.compactMap(\.metadata.location)
        var span = 0.0
        for a in points { for b in points { span = max(span, PlaceIndex.kilometres(a, b)) } }
        return StoryFacts(place: place, country: country, towns: towns, days: days,
                          rollCount: photos.filter { !$0.metadata.isScreenshot }.count, span: span >= 20 ? Int(span.rounded()) : nil)
    }
}
