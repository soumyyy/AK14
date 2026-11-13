import Core
import Foundation

extension TasteCommand {
    /// What the owner has asked of a finished option, each as a check on the rendered layout.
    /// The source of every rule is an owner verdict or note (tasks/todo.md, docs/taste/).
    struct Rule: Sendable {
        var name: String
        /// True when the rule judges the planner's selection rather than the layout engine.
        var selection = false
        /// Returns the slides (1-based) that break the rule.
        var broken: @Sendable ([ResolvedSlide], [TasteCritic.Finding]) -> [Int]
    }

    static let contractRules: [Rule] = [
        Rule(name: "no photo floats on a blank page") { _, findings in
            findings.filter { $0.kind == .deadSpace }.map { $0.slide + 1 }
        },
        Rule(name: "photos sharing a slide share a setting") { _, findings in
            findings.filter { $0.kind == .mixedScene }.map { $0.slide + 1 }
        },
        Rule(name: "everyone shown comes out well") { _, findings in
            findings.filter { $0.kind == .peopleLook }.map { $0.slide + 1 }
        },
        Rule(name: "the first page shows someone who comes out well") { _, findings in
            findings.filter { $0.kind == .coverPeople }.map { $0.slide + 1 }
        },
        Rule(name: "no slide edge cuts through a person") { _, findings in
            findings.filter { $0.kind == .seamCut }.map { $0.slide + 1 }
        },
        Rule(name: "the cover photo fills at least half the page") { _, findings in
            findings.filter { $0.kind == .weakCover }.map { $0.slide + 1 }
        },
        Rule(name: "a cover title is large and plainly worded") { slides, _ in
            guard let title = slides.first?.elements.first(where: { $0.kind == .text && $0.textRole == "title" }) else { return [] }
            let words = TitleVoice.acceptable(title.text ?? "")
            let large = (title.fontSize ?? 0) >= 40      // points on a 1080 px wide slide
            return words && large ? [] : [1]
        },
        Rule(name: "one ground for the whole option") { slides, _ in
            let open = slides.enumerated().filter { _, slide in
                TasteCritic.coverage(slide.elements.filter { $0.kind == .photo && $0.assetID != nil }) < 0.985
            }
            let grounds = Dictionary(grouping: open, by: { $0.element.background })
            guard grounds.count > 1, let common = grounds.max(by: { $0.value.count < $1.value.count })?.key else { return [] }
            return open.filter { $0.element.background != common }.map { $0.offset + 1 }
        },
        Rule(name: "no date captions") { slides, _ in
            slides.enumerated().filter { $0.element.elements.contains { $0.kind == .text && $0.textRole == "caption" } }.map { $0.offset + 1 }
        },
        Rule(name: "no near-duplicate on the next slide") { _, findings in
            findings.filter { $0.kind == .lookalikeNeighbours }.map { $0.slide + 1 }
        },
        // Research rules (planner v14 sources; owner preferred the edge-to-edge proto-1, 2026-11-12).
        Rule(name: "every slide is edge to edge") { slides, _ in
            slides.enumerated().filter { _, slide in
                TasteCritic.coverage(slide.elements.filter { $0.kind == .photo && $0.assetID != nil }) < 0.985
            }.map { $0.offset + 1 }
        },
        Rule(name: "no text on photo slides") { slides, _ in
            slides.enumerated().filter { $0.element.elements.contains { $0.kind == .text } }.map { $0.offset + 1 }
        },
        Rule(name: "5 to 20 slides", selection: true) { slides, _ in
            slides.isEmpty || (5...20).contains(slides.count) ? [] : [slides.count]
        },
    ]

    /// Checks every designed option of a review against the owner's rules. Returns the report and
    /// how many option/rule pairs fail in the recomposed ("after") stage.
    /// `layoutFailures` counts only the rules the layout engine answers for, not the selection.
    static func contract(directory: URL) throws -> (markdown: String, failures: Int, layoutFailures: Int) {
        let reviews = try JSONCoding.decoder.decode([RunReview].self, from: Data(contentsOf: directory.appending(path: "taste.json")))
        var lines = ["# Owner contract", ""], failures = 0, layoutFailures = 0
        for stage in ["before", "after"] {
            var broken = 0, options = 0, layoutBroken = 0
            var rows: [String] = []
            for review in reviews {
                var photoSets: [(option: String, photos: Set<AssetID>)] = []
                defer {
                    for (i, a) in photoSets.enumerated() {
                        for b in photoSets.dropFirst(i + 1) {
                            let overlap = Double(a.photos.intersection(b.photos).count) / Double(max(1, a.photos.union(b.photos).count))
                            guard overlap > ComposerEngine.maximumOptionOverlap else { continue }
                            broken += 1
                            rows.append("  - \(review.runID.suffix(6)) \(a.option)/\(b.option): options share at most half their photos [selection] (\(Int((overlap * 100).rounded()))%)")
                        }
                    }
                }
                for option in (stage == "before" ? review.before : review.after) where option.option != CarouselPlan.baselineID {
                    // The stored original's layouts are not kept in the review folder; its findings are.
                    var slides: [ResolvedSlide] = []
                    if stage == "after" {
                        let folder = directory.appending(path: "\(review.runID)/layouts/\(option.option)")
                        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
                        slides = files.compactMap { try? JSONCoding.decoder.decode(ResolvedSlide.self, from: Data(contentsOf: folder.appending(path: $0))) }
                    }
                    options += 1
                    if !slides.isEmpty { photoSets.append((option.option, Set(slides.flatMap { $0.elements.compactMap(\.assetID) }))) }
                    for rule in contractRules {
                        let hit = rule.broken(slides, option.findings)
                        guard !hit.isEmpty else { continue }
                        broken += 1
                        if !rule.selection { layoutBroken += 1 }
                        rows.append("  - \(review.runID.suffix(6)) \(option.option): \(rule.name)\(rule.selection ? " [selection]" : "") (slide \(hit.map(String.init).joined(separator: ", ")))")
                    }
                }
            }
            lines.append("- \(stage): \(options) designed options, \(broken) broken rules")
            lines += rows
            if stage == "after" { failures = broken; layoutFailures = layoutBroken }
        }
        return (lines.joined(separator: "\n"), failures, layoutFailures)
    }
}
