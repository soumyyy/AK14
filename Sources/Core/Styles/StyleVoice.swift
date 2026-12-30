import Foundation

/// Short lines for prints, notes and bubbles. They say what the photo shows or when it was taken, never a
/// story nobody told. Each line is used once per carousel.
struct StyleVoice {
    private let facts: StoryFacts
    private var said: Set<String> = []
    private var turn = 0
    init(_ facts: StoryFacts) { self.facts = facts }

    private static func has(_ p: StylePhoto, _ words: [String]) -> Bool {
        p.features?.labels.prefix(7).contains { l in words.contains { l.identifier.contains($0) } } == true
    }
    private static func lines(for p: StylePhoto) -> [String] {
        let faces = p.faces.count
        var out: [String] = []
        if has(p, ["haze", "fog"]) || (has(p, ["cloudy"]) && has(p, ["hill", "mountain"])) { out += ["head in the clouds", "somewhere up there", "no view, 10/10"] }
        if has(p, ["ocean", "beach", "water_body", "shore"]) { out += ["salt air", "low tide", "feet in"] }
        if has(p, ["sunset", "sunrise"]) { out += ["last light", "wait for it"] }
        if has(p, ["night"]) { out += ["way past bedtime", "still up"] }
        if has(p, ["food", "dessert", "drink", "tableware", "plate"]) { out += ["seconds, obviously", "worth the drive"] }
        if faces >= 5 { out += ["the whole lot", "everyone, for once", "nobody blinked"] }
        else if faces == 2 { out += ["these two", "partners in crime", "not even posing"] }
        else if faces >= 3 { out += ["my people", "good company"] }
        else if p.kind == .people { out += ["don’t look now", "caught it", "one for the frame"] }
        if has(p, ["hill", "mountain"]) { out += ["the long way up", "all this green"] }
        if has(p, ["agriculture", "farm", "plant", "shrub"]) { out += ["tea country air", "green on green"].filter { !$0.contains("tea") } }
        if p.kind == .place { out += ["pull over here", "look at that", "this view"] }
        if p.kind == .detail { out += ["small things", "keep this one"] }
        return out
    }
    mutating func note(_ p: StylePhoto) -> String? {
        guard let line = Self.lines(for: p).first(where: { !said.contains($0) }) else { return nil }
        said.insert(line); return line
    }
    /// What goes under a print: the town, then the time, then a line about the picture.
    mutating func caption(_ p: StylePhoto) -> String {
        turn += 1
        let options: [String?] = turn % 3 == 0 ? [note(p), p.town?.lowercased(), p.clock] : turn % 3 == 1 ? [p.town?.lowercased(), note(p), p.clock] : [p.clock, note(p)]
        return options.compactMap { $0 }.first { turn % 3 != 1 || !said.contains($0) }.map { said.insert($0); return $0 } ?? p.clock ?? ""
    }
    /// A short exchange. Numbers and places in it are real.
    mutating func chat() -> (String, String)? {
        var pairs: [(String, String)] = [("how was it", "look"), ("coming back?", "no")]
        if facts.rollCount >= 40 { pairs.insert(("send pics", "sending \(facts.rollCount)"), at: 0) }
        if let place = facts.place { pairs.insert(("where are you", place.lowercased()), at: 1) }
        if let early = facts.days.compactMap(\.first).filter({ $0.count >= 16 }).min(by: { $0.dropFirst(11) < $1.dropFirst(11) }),
           let hour = Int(early.dropFirst(11).prefix(2)), hour < 8, let clock = StoryFacts.clock(early) { pairs.append(("you up?", "since \(clock)")) }
        pairs += [("one more photo", "last one i swear"), ("reply to my email", "bad signal"), ("miss me?", "who’s this")]
        guard let pair = pairs.first(where: { !said.contains($0.0) }) else { return nil }
        said.insert(pair.0); return pair
    }
}
