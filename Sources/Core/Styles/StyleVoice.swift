import Foundation

/// Short lines for prints, notes and margins: where a photo was taken, then when. Nothing here is made up, and
/// nothing is said twice. When a photo has no facts left, it gets no words.
struct StyleVoice {
    private let facts: StoryFacts
    private var said: Set<String> = []
    init(_ facts: StoryFacts) { self.facts = facts; said = [facts.title.lowercased()] }

    mutating func note(_ p: StylePhoto) -> String? {
        let day = facts.day(p.day)
        let when = day.map { [$0.weekday.lowercased(), StoryFacts.daypart(p.local)].compactMap { $0 }.joined(separator: " ") }
        guard let line = [p.town?.lowercased(), when].compactMap({ $0 }).first(where: { !said.contains($0) }) else { return nil }
        said.insert(line); return line
    }
    /// What goes under a print, or nothing: a blank edge is how most prints come.
    mutating func caption(_ p: StylePhoto) -> String { note(p) ?? "" }
}
