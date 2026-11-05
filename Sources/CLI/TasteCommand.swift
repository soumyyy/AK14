import Analysis
import Core
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The taste loop: recompose copies of stored runs, render them, let the critic review the finished
/// slides, write one contact sheet per option for a judge to look at, and keep the judge's verdicts.
/// Stored runs are never modified.
enum TasteCommand {
    struct OptionReview: Codable {
        var option: String
        var slides: Int
        var photos: Int
        var multiPhotoSlides: Int
        var coverage: [Double]
        var findings: [TasteCritic.Finding]
        var cost: Double
        var sheet: String
    }

    struct RunReview: Codable {
        var runID: String
        var before: [OptionReview]
        var after: [OptionReview]
        /// Mean photo overlap (Jaccard) between designed options, before and after.
        var overlapBefore: Double
        var overlapAfter: Double
        var warnings: [String]
    }

    struct Verdict: Codable {
        var runID: String
        var option: String
        var stage: String
        var rating: String
        var tags: [String]
        var note: String?
        var rater: String
        var decidedAt: Date
        var criticCost: Double?
    }

    static func review(runDirectories: [URL], source: URL, out: URL, cache: URL) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
        var reviews: [RunReview] = []
        for runDirectory in runDirectories {
            let runID = runDirectory.lastPathComponent
            let target = out.appending(path: runID, directoryHint: .isDirectory)
            try? fm.removeItem(at: target)
            try fm.copyItem(at: runDirectory, to: target)
            let sheets = target.appending(path: "sheets", directoryHint: .isDirectory)
            try fm.createDirectory(at: sheets, withIntermediateDirectories: true)

            let before = try reviewOptions(target, stage: "before", cache: cache, sheets: sheets)
            try RerenderCommand.rerender(runDirectory: target, source: source, recompose: true, cacheDirectory: cache)
            let after = try reviewOptions(target, stage: "after", cache: cache, sheets: sheets)
            let concepts = try RunStore.open(target).read(ConceptsReport.self, from: "plans/director.json")
            reviews.append(RunReview(runID: runID, before: before, after: after,
                                     overlapBefore: try overlap(runDirectory, options: before.map(\.option)),
                                     overlapAfter: try overlap(target, options: after.map(\.option)),
                                     warnings: concepts.warnings))
        }
        try JSONCoding.encoder.encode(reviews).write(to: out.appending(path: "taste.json"))
        let markdown = report(reviews)
        try Data(markdown.utf8).write(to: out.appending(path: "taste.md"))
        _ = try page(directory: out, rater: "owner")
        return markdown
    }

    /// Writes `rate.html`: one contact sheet at a time, shuffled and blind (stage, critic, and other
    /// raters stay hidden until revealed). Marks persist in the browser; "Download ratings" saves
    /// `verdicts-<rater>.json` for `ak14 taste import`.
    static func page(directory: URL, rater: String) throws -> URL {
        struct Card: Encodable {
            var runID: String, run: Int, option: String, stage: String, sheet: String, cost: Double
            var findings: [String], others: [String]
        }
        let reviews = try JSONCoding.decoder.decode([RunReview].self, from: Data(contentsOf: directory.appending(path: "taste.json")))
        let verdicts = (try? loadVerdicts(directory)) ?? []
        var cards: [Card] = []
        for (number, review) in reviews.enumerated() {
            for (stage, options) in [("before", review.before), ("after", review.after)] {
                for option in options where option.option != CarouselPlan.baselineID {
                    let others = verdicts.filter { $0.runID == review.runID && $0.option == option.option && $0.stage == stage && $0.rater != rater }
                        .map { v in "\(v.rater): \(v.rating)" + (v.tags.isEmpty ? "" : " (\(v.tags.joined(separator: ", ")))") + (v.note.map { ". \($0)" } ?? "") }
                    cards.append(Card(runID: review.runID, run: number + 1, option: option.option, stage: stage,
                                      sheet: option.sheet, cost: option.cost,
                                      findings: option.findings.map { "Slide \($0.slide + 1): \($0.detail)" }, others: others))
                }
            }
        }
        // A stable shuffle so before and after of the same option are not side by side.
        func fnv(_ s: String) -> UInt64 { s.utf8.reduce(14695981039346656037) { ($0 ^ UInt64($1)) &* 1099511628211 } }
        cards.sort { fnv($0.runID + $0.option + $0.stage) < fnv($1.runID + $1.option + $1.stage) }

        struct PageData: Encodable { var id: String, rater: String, runs: Int, cards: [Card], tags: [[String]] }
        let tags: [[String]] = [["weak-cover", "weak cover"], ["dead-space", "empty space"], ["tiny-faces", "faces too small"],
                                ["lookalike-neighbours", "repeated shot"], ["monotony", "monotonous"], ["bad-crop", "bad crop"],
                                ["off-story", "off-story photo"], ["mixed-event", "mixed events"], ["cover-type", "cover text"],
                                ["order", "awkward order"]]
        let data = PageData(id: directory.standardizedFileURL.path, rater: rater, runs: reviews.count, cards: cards, tags: tags)
        let json = String(decoding: try JSONEncoder().encode(data), as: UTF8.self).replacingOccurrences(of: "</", with: "<\\/")
        let url = directory.appending(path: "rate.html")
        try Data(ratePage.replacingOccurrences(of: "__DATA__", with: json).utf8).write(to: url)
        return url
    }

    /// Merges a downloaded `verdicts-<rater>.json` into `verdicts.json`. A newer mark for the same
    /// run, option, stage and rater replaces the older one. Returns the number imported.
    static func importVerdicts(directory: URL, file: URL) throws -> Int {
        let incoming = try JSONCoding.decoder.decode([Verdict].self, from: Data(contentsOf: file))
        let url = directory.appending(path: "verdicts.json")
        var verdicts = (try? JSONCoding.decoder.decode([Verdict].self, from: Data(contentsOf: url))) ?? []
        for verdict in incoming {
            verdicts.removeAll { $0.runID == verdict.runID && $0.option == verdict.option && $0.stage == verdict.stage && $0.rater == verdict.rater }
            verdicts.append(verdict)
        }
        try JSONCoding.encoder.encode(verdicts).write(to: url, options: .atomic)
        return incoming.count
    }

    private static func loadVerdicts(_ directory: URL) throws -> [Verdict] {
        try JSONCoding.decoder.decode([Verdict].self, from: Data(contentsOf: directory.appending(path: "verdicts.json")))
    }

    static func verdict(directory: URL, run: String, option: String, stage: String, rating: String,
                        tags: [String], note: String?, rater: String) throws {
        let url = directory.appending(path: "verdicts.json")
        var verdicts = (try? JSONCoding.decoder.decode([Verdict].self, from: Data(contentsOf: url))) ?? []
        let reviews = (try? JSONCoding.decoder.decode([RunReview].self, from: Data(contentsOf: directory.appending(path: "taste.json")))) ?? []
        let review = reviews.first { $0.runID == run }
        let cost = (stage == "before" ? review?.before : review?.after)?.first { $0.option == option }?.cost
        verdicts.removeAll { $0.runID == run && $0.option == option && $0.stage == stage && $0.rater == rater }
        verdicts.append(Verdict(runID: run, option: option, stage: stage, rating: rating, tags: tags, note: note,
                                rater: rater, decidedAt: Date(), criticCost: cost))
        try JSONCoding.encoder.encode(verdicts).write(to: url)
    }

    /// Verdict counts per stage, defect tags, and whether the critic agrees with the judge
    /// (options judged worse should carry a higher critic cost).
    static func summary(directory: URL, rater: String? = nil) throws -> String {
        let verdicts = try loadVerdicts(directory).filter { rater == nil || $0.rater == rater }
        var lines = ["# Taste verdicts" + (rater.map { " (\($0))" } ?? ""), ""]
        for stage in ["before", "after"] {
            let group = verdicts.filter { $0.stage == stage && $0.option != CarouselPlan.baselineID }
            guard !group.isEmpty else { continue }
            let count = { (rating: String) in group.filter { $0.rating == rating }.count }
            lines.append("- \(stage): \(group.count) designed options · yes \(count("yes")) · almost \(count("almost")) · no \(count("no"))")
            let tags = Dictionary(grouping: group.flatMap(\.tags), by: { $0 }).mapValues(\.count)
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            if !tags.isEmpty { lines.append("  - defects: " + tags.map { "\($0.key) \($0.value)" }.joined(separator: ", ")) }
        }
        // Pairwise agreement between critic cost and verdicts across all judged options.
        let rank = ["yes": 0, "almost": 1, "no": 2]
        let judged = verdicts.filter { $0.criticCost != nil && $0.option != CarouselPlan.baselineID }
        var agree = 0, total = 0
        for i in judged.indices { for j in judged.indices where j > i {
            let a = judged[i], b = judged[j]
            guard let ra = rank[a.rating], let rb = rank[b.rating], ra != rb,
                  let ca = a.criticCost, let cb = b.criticCost, ca != cb else { continue }
            total += 1
            if (ra > rb) == (ca > cb) { agree += 1 }
        } }
        lines.append("")
        lines.append(total == 0 ? "- critic agreement: no decisive pairs yet"
                     : "- critic agreement with verdicts: \(agree)/\(total) decisive pairs (\(Int((100 * Double(agree) / Double(total)).rounded()))%)")
        return lines.joined(separator: "\n")
    }

    // MARK: - Helpers

    private static func reviewOptions(_ run: URL, stage: String, cache: URL, sheets: URL) throws -> [OptionReview] {
        let fm = FileManager.default
        let store = RunStore.open(run)
        let featureList = try store.read([PhotoFeatures].self, from: "cache/features.json")
        let features = Dictionary(featureList.map { ($0.assetID, $0) }, uniquingKeysWith: { a, _ in a })
        let index = FeaturePrintIndex(cacheRoot: cache, features: features)
        let options = ((try? fm.contentsOfDirectory(atPath: run.appending(path: "layouts").path)) ?? []).sorted()
        return try options.map { option in
            let folder = run.appending(path: "layouts/\(option)")
            let files = try fm.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }.sorted()
            let slides = try files.map { try JSONCoding.decoder.decode(ResolvedSlide.self, from: Data(contentsOf: folder.appending(path: $0))) }
            let assets = slides.flatMap { $0.elements.compactMap { $0.kind == .photo ? $0.assetID : nil } }
            let critique = TasteCritic.review(slides, features: features, distances: index.distances(among: assets))
            let pngs = try fm.contentsOfDirectory(atPath: run.appending(path: "slides/\(option)").path)
                .filter { $0.hasSuffix(".png") }.sorted().map { run.appending(path: "slides/\(option)/\($0)") }
            let sheetURL = sheets.appending(path: "\(stage)-\(option).jpg")
            try contactSheet(pngs, findings: critique.findings, to: sheetURL)
            return OptionReview(option: option, slides: slides.count, photos: Set(assets).count,
                                multiPhotoSlides: slides.filter { $0.elements.filter { $0.kind == .photo }.count > 1 }.count,
                                coverage: critique.coverage, findings: critique.findings, cost: critique.cost,
                                sheet: "\(run.lastPathComponent)/sheets/\(sheetURL.lastPathComponent)")
        }
    }

    /// Mean photo overlap (Jaccard) between the run's designed options.
    private static func overlap(_ root: URL, options: [String]) throws -> Double {
        let designed = options.filter { $0 != CarouselPlan.baselineID }
        let sets: [Set<AssetID>] = try designed.map { option in
            let folder = root.appending(path: "layouts/\(option)")
            let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }
            return Set(try files.flatMap { file in
                try JSONCoding.decoder.decode(ResolvedSlide.self, from: Data(contentsOf: folder.appending(path: file)))
                    .elements.compactMap { $0.kind == .photo ? $0.assetID : nil }
            })
        }
        var total = 0.0, pairs = 0
        for i in sets.indices { for j in sets.indices where j > i {
            total += Double(sets[i].intersection(sets[j]).count) / Double(max(1, sets[i].union(sets[j]).count)); pairs += 1
        } }
        return pairs == 0 ? 0 : total / Double(pairs)
    }

    /// One row of slides at 360 px wide, with a red bar under every slide the critic flagged.
    private static func contactSheet(_ slides: [URL], findings: [TasteCritic.Finding], to url: URL) throws {
        let images = slides.compactMap { CGImageSourceCreateWithURL($0 as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
        guard let first = images.first else { return }
        let width = 360, height = Int(Double(first.height) / Double(first.width) * 360), gap = 12, bar = 10
        let canvasWidth = images.count * width + (images.count + 1) * gap
        let canvasHeight = height + 2 * gap + bar
        guard let context = CGContext(data: nil, width: canvasWidth, height: canvasHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.setFillColor(CGColor(gray: 0.55, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
        context.interpolationQuality = .high
        for (index, image) in images.enumerated() {
            let x = gap + index * (width + gap)
            context.draw(image, in: CGRect(x: x, y: gap + bar, width: width, height: height))
            let cost = findings.filter { $0.slide == index }.reduce(0) { $0 + $1.cost }
            if cost > 0 {
                context.setFillColor(CGColor(red: 0.85, green: 0.1, blue: 0.1, alpha: min(1, 0.35 + cost / 2)))
                context.fill(CGRect(x: x, y: gap / 2, width: width, height: bar))
            }
        }
        guard let output = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, output, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        CGImageDestinationFinalize(destination)
    }

    private static func report(_ reviews: [RunReview]) -> String {
        func row(_ o: OptionReview) -> String {
            let kinds = Dictionary(grouping: o.findings, by: \.kind.rawValue).map { "\($0.key)×\($0.value.count)" }.sorted()
            return "| \(o.option) | \(o.slides) | \(o.photos) | \(o.multiPhotoSlides) | \(String(format: "%.2f", o.cost)) | \(kinds.joined(separator: ", ")) |"
        }
        var lines = ["# Taste review", ""]
        for review in reviews {
            lines += ["## \(review.runID)", "",
                      String(format: "Designed-option photo overlap: %.2f before → %.2f after", review.overlapBefore, review.overlapAfter), ""]
            for (stage, options) in [("Before", review.before), ("After", review.after)] {
                lines += ["**\(stage)**", "", "| option | slides | photos | multi-photo slides | critic cost | findings |",
                          "|---|---|---|---|---|---|"]
                lines += options.map(row)
                lines.append("")
            }
        }
        let designed = { (options: [OptionReview]) in options.filter { $0.option != CarouselPlan.baselineID } }
        let costBefore = reviews.flatMap { designed($0.before) }.map(\.cost)
        let costAfter = reviews.flatMap { designed($0.after) }.map(\.cost)
        func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
        lines.append(String(format: "Mean critic cost of designed options: %.2f before → %.2f after", mean(costBefore), mean(costAfter)))
        return lines.joined(separator: "\n")
    }
}
