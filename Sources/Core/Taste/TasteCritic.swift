import Foundation

/// An unordered pair of photos, used to look up precomputed visual distances.
public struct AssetPair: Hashable, Sendable {
    public let a: AssetID, b: AssetID
    public init(_ x: AssetID, _ y: AssetID) {
        if x.rawValue <= y.rawValue { a = x; b = y } else { a = y; b = x }
    }
}

/// Looks at a finished carousel (resolved slides, not page structure) and reports what a picky
/// viewer would notice: lonely photos floating in blank space, faces too small to read on a phone,
/// two look-alike shots on adjacent slides, a monotonous run of same-size cards, and a weak cover.
/// Every finding is a soft cost; the critic never makes safety decisions.
public enum TasteCritic {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case deadSpace = "dead-space"
        case tinyFaces = "tiny-faces"
        case lookalikeNeighbours = "lookalike-neighbours"
        case monotony
        case weakCover = "weak-cover"
        case mixedScene = "mixed-scene"
        case peopleLook = "people-look"
        case coverPeople = "cover-people"
        case seamCut = "seam-cut"
    }

    public struct Finding: Codable, Sendable, Equatable {
        public var kind: Kind
        /// Zero-based slide index.
        public var slide: Int
        public var cost: Double
        public var detail: String
    }

    public struct Report: Codable, Sendable, Equatable {
        public var findings: [Finding]
        public var cost: Double { findings.reduce(0) { $0 + $1.cost } }
        /// Photo coverage per slide (0...1), for reports.
        public var coverage: [Double]
    }

    /// Weights are in PageSearch score units so the two can be added.
    public enum Weights {
        /// A single photo covering less than this share of its slide reads as a floating card,
        /// when the card sits on a ground drawn from its photo.
        public static let lonelyCoverage = 0.5
        /// The same on a white or cream page. Owner ratings rejected 0.51-0.53 cards on white
        /// ("so many white areas") and accepted bordered cards at 55-66%.
        public static let blankCoverage = 0.58
        public static let deadSpace = 8.0
        /// Smallest readable relevant face height, as a share of slide height.
        public static let faceHeight = 0.045
        public static let tinyFaces = 12.0
        /// Feature-print distance below which two photos are near-duplicates (IMG calibration:
        /// <=0.30 same moment reframed, ~0.35 different pose, random pairs ~1.0). Owners read two
        /// poses of one moment on consecutive slides as a sequence, so only near-duplicates count.
        public static let lookalikeDistance = 0.25
        public static let lookalike = 2.5
        public static let monotony = 0.8
        public static let coverCoverage = 0.5
        public static let weakCover = 8.0
        /// Two photos on one slide from different settings. The search already charges this in
        /// full, so the review only breaks ties; together they stay under a slide over the limit.
        public static let mixedScene = 0.9
        /// A photo the triage marked as unkind to someone in it.
        public static let peopleLook = 6.0
    }

    /// Share of the slide a frame covers, clipped to the slide.
    static func visibleArea(_ frame: UnitRect) -> Double {
        let w = max(0, min(1, frame.x + frame.width) - max(0, frame.x))
        let h = max(0, min(1, frame.y + frame.height) - max(0, frame.y))
        return w * h
    }

    public static func review(_ plan: CarouselPlan, context: CompositionContext) -> Report {
        let slides = plan.slides.compactMap { $0.placement?.slide }
        guard slides.count == plan.slides.count else { return Report(findings: [], coverage: []) }
        let poor = Set(context.triage.filter { $0.value.peopleComeOutBadly }.keys)
        let good = Set(context.triage.filter { $0.value.people == "good" }.keys)
        return review(slides, features: context.features, distances: context.visualDistances, photos: context.photos,
                      poorPeople: poor, goodPeople: good)
    }

    public static func review(_ slides: [ResolvedSlide], features: [AssetID: PhotoFeatures],
                              distances: [AssetPair: Double], photos records: [AssetID: PhotoRecord] = [:],
                              poorPeople: Set<AssetID> = [], goodPeople: Set<AssetID> = []) -> Report {
        let shown = Set(slides.flatMap { $0.elements.compactMap { $0.kind == .photo ? $0.assetID : nil } })
        var findings: [Finding] = []
        var coverage: [Double] = []
        var dominant: [Double] = []
        for (index, slide) in slides.enumerated() {
            let photos = slide.elements.filter { $0.kind == .photo && $0.assetID != nil }
            let titled = slide.elements.contains { $0.kind == .text && $0.textRole == "title" }
            let covered = Self.coverage(photos)
            coverage.append(covered)
            dominant.append(photos.map { $0.frame.width * $0.frame.height }.max() ?? 0)
            if index == 0, !shown.isDisjoint(with: goodPeople),
               !photos.contains(where: { $0.assetID.map(goodPeople.contains) ?? false }) {
                findings.append(Finding(kind: .coverPeople, slide: index, cost: Weights.peopleLook,
                                        detail: "the first page shows no one, though the story has people who come out well"))
            }
            // A photo cropped at a slide's side edge through a face: the other half is on the next slide.
            if photos.contains(where: { photo in
                guard let crop = photo.crop, let id = photo.assetID else { return false }
                let left = photo.frame.x <= 0.001 && crop.x > 0.02, right = photo.frame.x + photo.frame.width >= 0.999 && crop.x + crop.width < 0.98
                guard left || right, crop.width < 0.75 else { return false }
                return [left ? crop.x : nil, right ? crop.x + crop.width : nil].compactMap { $0 }
                    .contains { CropPlanner.cutsPerson(atX: $0, features[id]) }
            }) {
                findings.append(Finding(kind: .seamCut, slide: index, cost: Weights.peopleLook,
                                        detail: "a slide edge cuts through a person"))
            }
            if photos.contains(where: { $0.assetID.map(poorPeople.contains) ?? false }) {
                findings.append(Finding(kind: .peopleLook, slide: index, cost: Weights.peopleLook,
                                        detail: "someone in this photo does not come out well"))
            }

            // A lone photo on a mostly empty page. Multi-photo pages use white space on purpose,
            // and a cover title can own the empty band.
            let lonely = Ground.isToned(slide.background) ? Weights.lonelyCoverage : Weights.blankCoverage
            if photos.count == 1, covered < lonely {
                let empty = lonely - covered
                let cost = Weights.deadSpace * empty * (titled ? 0.4 : 1)
                findings.append(Finding(kind: .deadSpace, slide: index, cost: cost,
                                        detail: "one photo covers \(percent(covered)) of the slide"))
            }

            if let smallest = photos.compactMap({ renderedFaceHeight($0, features: features) }).min(),
               smallest < Weights.faceHeight {
                findings.append(Finding(kind: .tinyFaces, slide: index,
                                        cost: Weights.tinyFaces * (Weights.faceHeight - smallest),
                                        detail: "faces render at \(percent(smallest)) of slide height"))
            }

            let strangers = records.isEmpty ? 0
                // The tail of a photo carried over from the previous slide is not a second photo on
                // this one: the owner rated such a slide yes (a05714 c2, 2026-11-12).
                : SceneKinship.strangers(photos.filter { visibleArea($0.frame) >= 0.15 }.compactMap(\.assetID),
                                         features: features, photos: records)
            if strangers > 0 {
                findings.append(Finding(kind: .mixedScene, slide: index, cost: Weights.mixedScene,
                                        detail: "photos from different settings share the slide"))
            }

            if index == 0 {
                let main = photos.map { $0.frame.width * $0.frame.height }.max() ?? 0
                if main < Weights.coverCoverage {
                    findings.append(Finding(kind: .weakCover, slide: 0,
                                            cost: Weights.weakCover * (Weights.coverCoverage - main),
                                            detail: "cover photo fills \(percent(main)) of the page"))
                }
            }
        }

        // Look-alikes on neighbouring slides (or one slide apart): the viewer sees a repeat.
        let assets = slides.map { slide in slide.elements.compactMap { $0.kind == .photo ? $0.assetID : nil } }
        for index in assets.indices {
            for gap in 1...2 where index + gap < assets.count {
                var closest: Double?
                for a in assets[index] { for b in assets[index + gap] where a != b {
                    if let d = distances[AssetPair(a, b)] { closest = min(closest ?? d, d) }
                } }
                if let d = closest, d < Weights.lookalikeDistance {
                    let strength = (Weights.lookalikeDistance - d) / Weights.lookalikeDistance
                    findings.append(Finding(kind: .lookalikeNeighbours, slide: index + gap,
                                            cost: Weights.lookalike * (0.5 + strength) * (gap == 1 ? 1 : 0.5),
                                            detail: String(format: "repeats slide %d (distance %.2f)", index + 1, d)))
                }
            }
        }

        // Three same-size single cards in a row: no scale contrast.
        if dominant.count >= 3 {
            for index in 2..<dominant.count {
                let window = dominant[(index - 2)...index]
                let singles = (index - 2...index).allSatisfy { coverage[$0] < 0.95 && slides[$0].elements.filter { $0.kind == .photo }.count == 1 }
                if singles, (window.max()! - window.min()!) < 0.12 {
                    findings.append(Finding(kind: .monotony, slide: index, cost: Weights.monotony,
                                            detail: "third same-size card in a row"))
                }
            }
        }
        return Report(findings: findings, coverage: coverage)
    }

    /// Share of the canvas covered by at least one photo (rotation ignored), sampled on a grid.
    public static func coverage(_ photos: [ResolvedElement]) -> Double {
        guard !photos.isEmpty else { return 0 }
        let columns = 40, rows = 50
        var hits = 0
        for row in 0..<rows {
            let y = (Double(row) + 0.5) / Double(rows)
            for column in 0..<columns {
                let x = (Double(column) + 0.5) / Double(columns)
                if photos.contains(where: { x >= $0.frame.x && x <= $0.frame.x + $0.frame.width
                    && y >= $0.frame.y && y <= $0.frame.y + $0.frame.height }) { hits += 1 }
            }
        }
        return Double(hits) / Double(columns * rows)
    }

    /// Height of the smallest relevant face as a share of slide height. Relevant faces are the
    /// largest visible face and every face at least 40% of its height; background faces are ignored.
    static func renderedFaceHeight(_ element: ResolvedElement, features: [AssetID: PhotoFeatures]) -> Double? {
        guard let id = element.assetID, let faces = features[id]?.faces, !faces.isEmpty else { return nil }
        let crop = element.crop ?? UnitRect(x: 0, y: 0, width: 1, height: 1)
        let visible = faces.map(\.box).filter { box in
            let cx = box.x + box.width / 2, cy = box.y + box.height / 2
            return cx >= crop.x && cx <= crop.x + crop.width && cy >= crop.y && cy <= crop.y + crop.height
        }
        guard let largest = visible.map(\.height).max(), crop.height > 0 else { return nil }
        let smallest = visible.map(\.height).filter { $0 >= 0.4 * largest }.min() ?? largest
        return smallest / crop.height * element.frame.height
    }

    private static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}

/// Look-alike distances stored with a run, so every later composition (reroll, recompose, edits)
/// sees exactly what the first composition saw.
public enum VisualDistances {
    public static let file = "cache/visual-distances.json"

    public struct Record: Codable, Sendable, Equatable {
        public var a: AssetID, b: AssetID, distance: Double
    }

    public static func records(_ distances: [AssetPair: Double]) -> [Record] {
        distances.map { Record(a: $0.key.a, b: $0.key.b, distance: $0.value) }
            .sorted { $0.a.rawValue != $1.a.rawValue ? $0.a.rawValue < $1.a.rawValue : $0.b.rawValue < $1.b.rawValue }
    }

    public static func map(_ records: [Record]) -> [AssetPair: Double] {
        Dictionary(records.map { (AssetPair($0.a, $0.b), $0.distance) }, uniquingKeysWith: { a, _ in a })
    }
}
