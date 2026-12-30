import Foundation

/// A finished look. It takes the photos of a story and lays out one continuous strip, ready to post or to open
/// in the editor.
public struct CarouselStyle: Sendable, Identifiable {
    public let id: String
    public let name: String
    /// What mood the look is in, so a long list can be browsed by taste.
    public enum Tone: String, Sendable, CaseIterable, Codable { case quiet, editorial, afterDark = "after dark", bold, playful, retro }
    public let tone: Tone
    /// One line on what it looks like.
    public let blurb: String
    /// The fewest photos it can make a post from.
    var least = 1
    /// The most it uses when it may choose. Past about ten slides people stop swiping.
    var most = 18
    /// How much this story suits the look, 0…1.
    let suits: @Sendable (StyleStory) -> Double
    let layout: @Sendable (inout Board) -> Void

    public func compose(_ story: StyleStory) -> CanvasDocument {
        // Looks made together differ in more than their paint: each has its own opening photo and its own words.
        var story = story
        let place = StyleLibrary.position(of: id) ?? 0
        if !story.keepOrder, story.covers.count > 1 { story.open(on: story.covers[(Int(story.seed % 1009) + place) % story.covers.count]) }
        // A place on the cover belongs over a photo taken there.
        let opener = story.photos.first?.town
        let titles = story.facts.titles.filter { $0.count <= 18 && !($0 == story.facts.place && opener.map { !$0.isEmpty && !(story.facts.place ?? "").contains($0) } == true && story.facts.towns.contains { story.facts.place?.contains($0) == true }) }
        story.facts.headline = titles.isEmpty ? nil : titles[(Int((story.seed >> 20) % 1013) + place) % titles.count]
        story.facts.seed = story.seed ^ SeededRandom.seed(id)
        var board = Board(story.trimmed(to: most), style: id)
        layout(&board)
        return board.document(style: id)
    }
}

public enum StyleLibrary {
    public static let version = "styles-5"
    private static let coded: [CarouselStyle] = [
        cutAndPaste, kraft, headline, theIssue, fieldNotes, dumpGrid, contactSheet, airMail, colourStory, photobooth, camcorder, galleryWall,
        cameraRoll, ticketStub, sundayPaper, riso, everyPhoto,
    ]
    /// Coded looks and the current themes, without the ones that have been retired. A coded look keeps its id.
    public static var all: [CarouselStyle] {
        let library = ThemeLibrary.current, taken = Set(coded.map(\.id))
        return (coded + library.styles.filter { !taken.contains($0.id) }).filter { !library.retired.contains($0.id) }
    }
    static func position(of id: String) -> Int? { all.firstIndex { $0.id == id } }
    public static func style(_ id: String) -> CarouselStyle? { all.first { $0.id == id } }

    /// Every look this story can carry, laid out and ready to render, best first. With an exact set, only looks
    /// that place every photo count.
    public static func documents(for story: StyleStory, exact: Bool = false) -> [(style: CarouselStyle, document: CanvasDocument)] {
        ranked(for: story).compactMap { style in
            let document = style.compose(story)
            guard document.slideCount > 0, !document.layers.isEmpty else { return nil }
            if exact, !Set(story.photos.map(\.id)).isSubset(of: Set(document.layers.filter { $0.kind == .photo }.compactMap(\.assetID))) { return nil }
            return (style, document)
        }
    }

    /// Styles in the order to offer them: best for these photos first. A look the photos cannot carry is left out.
    public static func ranked(for story: StyleStory) -> [CarouselStyle] {
        var scored: [(order: Int, style: CarouselStyle, score: Double)] = []
        for (order, style) in all.enumerated() where story.photos.count >= style.least {
            // A little luck, so the first look offered is not always the same one.
            let score = style.suits(story), luck = Double(SeededRandom.seed(style.id, String(story.seed)) % 1000) / 1000 * 0.12
            if score > 0 { scored.append((order, style, score + luck)) }
        }
        // Best first, but each mood gets heard before any speaks twice in a row.
        var out: [CarouselStyle] = [], heard: [CarouselStyle.Tone: Int] = [:]
        while !scored.isEmpty {
            func value(_ i: Int) -> Double { scored[i].score - 0.09 * Double(heard[scored[i].style.tone, default: 0]) }
            let best = scored.indices.max { value($0) == value($1) ? scored[$0].order > scored[$1].order : value($0) < value($1) }!
            let style = scored.remove(at: best).style
            heard[style.tone, default: 0] += 1; out.append(style)
        }
        return out
    }
}

extension StyleStory {
    func share(_ kind: StylePhoto.Kind) -> Double { Double(photos.filter { $0.kind == kind }.count) / Double(max(1, photos.count)) }
    /// Photos with a face big enough to crop to on its own.
    var portraits: [StylePhoto] {
        (photos + bench).filter { p in p.faces.contains { $0.box.height * Double(p.pixelHeight) >= 170 } }
    }
    var darkness: Double {
        let l = photos.compactMap { $0.features?.meanLuminance }
        return l.isEmpty ? 0 : 1 - l.reduce(0, +) / Double(l.count)
    }
}
