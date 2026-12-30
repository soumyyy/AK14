import Foundation

/// One photo as a style sees it.
public struct StylePhoto: Sendable, Equatable {
    public enum Kind: String, Sendable { case people, place, detail }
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

    public var isWide: Bool { aspect > 1.1 }
    public var faces: [FaceRegion] { features?.faces ?? [] }
    /// "5:46 pm"
    public var clock: String? { StoryFacts.clock(local) }
}

/// True things about the roll that a style may print. Styles never invent a place, a date or a story.
public struct StoryFacts: Sendable, Equatable {
    public struct Day: Sendable, Equatable {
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
    /// "Kerala", "Lisbon": the smallest name that covers the whole story. Nil without locations.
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
        return a == b ? "\(a) \(year)" : "\(a) – \(b) \(year)"
    }
    /// "May ’26"
    public var shortMonth: String? { days.first.map { Self.format($0.date, "MMM ''yy").replacingOccurrences(of: "'", with: "’") } }
    /// "29 May – 2 June"
    public var range: String? {
        guard let first = days.first, let last = days.last else { return nil }
        return first == last ? first.short : "\(first.short) – \(last.short)"
    }
    /// The words for a cover: the place, or the month, or nothing that pretends to know more.
    public var title: String { place ?? days.first.map { Self.format($0.date, "MMMM") } ?? "Lately" }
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
public struct StyleStory: Sendable {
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
    public init(photos: [StylePhoto], facts: StoryFacts, seed: UInt64, aspect: CarouselAspect) {
        self.photos = photos; self.facts = facts; self.seed = seed; self.aspect = aspect
    }

    /// The same story told with at most `count` photos. The cover and the closer stay, and so does the last photo
    /// of any day; the weakest of the rest go. A tight post beats a complete one.
    func trimmed(to count: Int) -> StyleStory {
        guard !isExact, photos.count > count, count > 2 else { return self }
        var out = self
        while out.photos.count > count {
            let perDay = Dictionary(grouping: out.photos, by: \.day).mapValues(\.count)
            let middle = out.photos.indices.dropFirst().dropLast()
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
        /// The order given is the order wanted.
        public var keepOrder = false
        /// A cover the planner already picked.
        public var cover: AssetID?
        /// Photos the planner picked, which outrank the rest.
        public var preferred: Set<AssetID> = []
        public var seed: UInt64 = 1
        public init(photos: [PhotoRecord], features: [AssetID: PhotoFeatures], ranked: [RankedCandidate], aspect: CarouselAspect) {
            self.photos = photos; self.features = features; self.ranked = ranked; self.aspect = aspect
        }
    }

    public static func build(_ request: Request, distance: (AssetID, AssetID) -> Double?) -> StyleStory {
        let records = Dictionary(request.photos.map { ($0.assetID, $0) }, uniquingKeysWith: { a, _ in a })
        let chosen: [AssetID] = request.exact ?? select(request, records: records, distance: distance)
        let chosenSet = Set(chosen)
        // Facts cover the days the carousel shows, counted over the whole roll.
        let shownDays = Set(chosen.compactMap { records[$0]?.metadata.localDateTime.map { String($0.prefix(10)) } })
        var towns: [AssetID: PlaceIndex.Place] = [:]
        for photo in request.photos {
            if let point = photo.metadata.location { towns[photo.assetID] = PlaceIndex.shared.place(near: point) }
        }
        let facts = facts(request.photos, shownDays: shownDays, places: towns, shown: chosenSet)
        let strengths = Dictionary(request.ranked.map { ($0.assetID, strength($0)) }, uniquingKeysWith: { a, _ in a })
        func photo(_ id: AssetID) -> StylePhoto? {
            guard let r = records[id] else { return nil }
            let date = r.metadata.localDateTime.map { String($0.prefix(10)) }
            return StylePhoto(id: id, aspect: Double(r.pixelWidth) / Double(max(1, r.pixelHeight)),
                              pixelWidth: r.pixelWidth, pixelHeight: r.pixelHeight, features: request.features[id],
                              strength: strengths[id] ?? 0.5, kind: kind(request.features[id]),
                              local: r.metadata.localDateTime, town: towns[id]?.town,
                              day: facts.days.first { $0.date == date }?.number)
        }
        var photos = chosen.compactMap(photo)
        if !request.keepOrder { photos = order(photos, cover: request.cover, aspect: request.aspect) }
        var story = StyleStory(photos: photos, facts: facts, seed: request.seed, aspect: request.aspect)
        story.keepOrder = request.keepOrder
        story.isExact = request.exact != nil
        if request.exact == nil {
            // Nothing that looks like a photo already shown, and only people: that is all the bench is for.
            for candidate in request.ranked where story.bench.count < 30 && !chosenSet.contains(candidate.assetID) {
                guard usable(candidate, request.features[candidate.assetID], records[candidate.assetID]),
                      let p = photo(candidate.assetID), p.kind == .people,
                      !(chosen + story.bench.map(\.id)).contains(where: { (distance(p.id, $0) ?? 1) < 0.35 }) else { continue }
                story.bench.append(p)
            }
        }
        return story
    }

    // MARK: - Choosing

    static func strength(_ r: RankedCandidate) -> Double {
        var s = r.effectiveScore
        if let t = r.triage { s += 0.08 * Double(t.strength - 3) + (t.people == "good" ? 0.05 : 0) }
        return s
    }

    static func kind(_ f: PhotoFeatures?) -> StylePhoto.Kind {
        guard let f else { return .place }
        if f.faces.contains(where: { $0.box.height >= 0.045 }) || f.humans.contains(where: { $0.height >= 0.3 }) { return .people }
        let detail = ["food", "dessert", "drink", "coffee", "plate", "tableware", "sign", "flower", "utensil", "cup", "fruit", "animal"]
        if f.labels.prefix(6).contains(where: { l in detail.contains { l.identifier.contains($0) } }) { return .detail }
        return .place
    }

    private static func usable(_ r: RankedCandidate, _ f: PhotoFeatures?, _ p: PhotoRecord?) -> Bool {
        guard let p, !p.metadata.isScreenshot, f?.isUtility != true, r.triage?.peopleComeOutBadly != true else { return false }
        let paper = ["document", "screenshot", "receipt", "map", "chalkboard"]
        if f?.labels.prefix(4).contains(where: { paper.contains($0.identifier) }) == true { return false }
        return !CandidateRanker.isWeakTriageCandidate(r)
    }

    /// Best first, each new photo paying for how much it looks like one already in. People, places and
    /// details are kept in balance so a style has something wide to run under and something small to pin on top.
    static func select(_ q: Request, records: [AssetID: PhotoRecord], distance: (AssetID, AssetID) -> Double?) -> [AssetID] {
        var pool = q.ranked.filter { usable($0, q.features[$0.assetID], records[$0.assetID]) }
        if pool.count < 8 { pool = q.ranked }
        let dated = Dictionary(grouping: pool) { records[$0.assetID]?.metadata.localDateTime.map { String($0.prefix(10)) } ?? "" }
        var picked: [AssetID] = [], counts: [StylePhoto.Kind: Int] = [:], perDay: [String: Int] = [:]
        var left = pool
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
                    strength(left[i]) + (q.preferred.contains(left[i].assetID) ? 0.18 : 0) - cost(left[i])
                }
                return value(a) == value(b) ? left[a].assetID > left[b].assetID : value(a) < value(b)
            }!
            let r = left.remove(at: best)
            // A near copy of a photo already in never helps, however good it is.
            if picked.contains(where: { (distance(r.assetID, $0) ?? 1) < 0.28 }) { continue }
            picked.append(r.assetID)
            counts[kind(q.features[r.assetID]), default: 0] += 1
            perDay[records[r.assetID]?.metadata.localDateTime.map { String($0.prefix(10)) } ?? "", default: 0] += 1
        }
        return picked
    }

    /// Capture order, with the strongest frame that fills a slide pulled to the front and a frame that
    /// breathes left for the end.
    static func order(_ photos: [StylePhoto], cover: AssetID?, aspect: CarouselAspect) -> [StylePhoto] {
        guard photos.count > 2 else { return photos }
        let box = Double(aspect.exportWidth) / Double(aspect.exportHeight)
        func coverValue(_ p: StylePhoto) -> Double {
            var v = p.strength
            let crop = CropPlanner.cover(imageAspect: p.aspect, boxAspect: box, features: p.features)
            if !CropPlanner.facesFit(p.features, crop: crop) { v -= 0.6 }
            if p.isWide { v -= 0.25 }
            let largest = p.faces.map(\.box.height).max() ?? 0
            v += p.kind == .people ? (largest > 0.05 && largest < 0.3 ? 0.18 : 0) : 0
            if p.faces.count > 4 { v -= 0.2 }
            if p.id == cover { v += 1 }
            return v
        }
        let first = photos.max { coverValue($0) == coverValue($1) ? $0.id > $1.id : coverValue($0) < coverValue($1) }!
        var rest = photos.filter { $0.id != first.id }.sorted {
            ($0.local ?? "9") == ($1.local ?? "9") ? $0.id < $1.id : ($0.local ?? "9") < ($1.local ?? "9")
        }
        let tail = rest.suffix(max(3, rest.count / 4))
        if let last = tail.filter({ $0.kind == .place }).max(by: { $0.strength < $1.strength }) {
            rest.removeAll { $0.id == last.id }; rest.append(last)
        }
        return [first] + rest
    }

    // MARK: - Facts

    static func facts(_ photos: [PhotoRecord], shownDays: Set<String>, places: [AssetID: PlaceIndex.Place],
                      shown: Set<AssetID>) -> StoryFacts {
        let byDay = Dictionary(grouping: photos.filter { !$0.metadata.isScreenshot && $0.metadata.localDateTime != nil }) {
            String($0.metadata.localDateTime!.prefix(10))
        }.filter { shownDays.contains($0.key) }
        func common<T: Hashable & Comparable>(_ values: [T]) -> T? {
            Dictionary(grouping: values, by: { $0 }).max { $0.value.count == $1.value.count ? $0.key > $1.key : $0.value.count < $1.value.count }?.key
        }
        let days = byDay.keys.sorted().enumerated().map { offset, date -> StoryFacts.Day in
            let group = byDay[date]!
            // Forwarded copies carry the time they were saved, so only the camera's own photos set the clock.
            let times = group.filter { $0.metadata.cameraModel != nil }.compactMap(\.metadata.localDateTime).sorted()
            return StoryFacts.Day(number: offset + 1, date: date, town: common(group.compactMap { places[$0.assetID]?.town }),
                                  photoCount: group.count, first: times.first, last: times.last)
        }
        let used = photos.filter { shown.contains($0.assetID) }
        let seen = used.compactMap { places[$0.assetID] }
        var place: String?, country: String?
        if !seen.isEmpty {
            func covers(_ key: KeyPath<PlaceIndex.Place, String>) -> String? {
                guard let name = common(seen.map { $0[keyPath: key] }), !name.isEmpty,
                      Double(seen.filter { $0[keyPath: key] == name }.count) >= 0.8 * Double(seen.count) else { return nil }
                return name
            }
            country = covers(\.country)
            place = covers(\.town) ?? covers(\.region) ?? country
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
