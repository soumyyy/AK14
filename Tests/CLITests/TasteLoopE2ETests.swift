@testable import CLI
@testable import Core
import CoreGraphics
import Director
import Foundation
import ImageIO
import Session
import Testing
import TestSupport

@Suite struct TasteLoopE2ETests {
    private func photoElement(_ id: String, _ frame: UnitRect) -> ResolvedElement {
        ResolvedElement(kind: .photo, assetID: AssetID(rawValue: id), text: nil, frame: frame, rotationDegrees: 0,
                        crop: UnitRect(x: 0, y: 0, width: 1, height: 1), zIndex: 0, opacity: 1, border: 0, shadow: false)
    }
    private func slide(_ index: Int, _ elements: [ResolvedElement]) -> ResolvedSlide {
        ResolvedSlide(index: index, primitive: .hero, requestedPrimitive: .hero, background: "#FFFFFF", grain: 0,
                      filmEdge: false, elements: elements, warnings: [])
    }

    @Test func criticFlagsWhatAViewerWouldNotice() {
        let full = UnitRect(x: 0, y: 0, width: 1, height: 1)
        let slides = [
            slide(0, [photoElement("card", UnitRect(x: 0.1, y: 0.25, width: 0.8, height: 0.5))]),   // lone card cover
            slide(1, [photoElement("a", full)]),
            slide(2, [photoElement("b", full)]),                                                   // repeats slide 2
            slide(3, [photoElement("c", UnitRect(x: 0, y: 0, width: 1, height: 0.5)),
                      photoElement("d", UnitRect(x: 0, y: 0.5, width: 1, height: 0.5))]),         // a pair page is fine
        ]
        var crowd = PhotoFeatures(assetID: AssetID(rawValue: "a"), analyzerVersion: "test")
        crowd.faces = [FaceRegion(box: UnitRect(x: 0.4, y: 0.4, width: 0.02, height: 0.02), captureQuality: nil)]
        let report = TasteCritic.review(slides, features: [crowd.assetID: crowd],
                                        distances: [AssetPair(AssetID(rawValue: "a"), AssetID(rawValue: "b")): 0.1])
        let kinds = Dictionary(grouping: report.findings, by: \.slide).mapValues { Set($0.map(\.kind)) }
        #expect(kinds[0] == [.deadSpace, .weakCover])
        #expect(kinds[1] == [.tinyFaces])
        #expect(kinds[2] == [.lookalikeNeighbours])
        #expect(kinds[3] == nil)
        #expect(abs(report.coverage[0] - 0.4) < 0.02 && report.coverage[3] > 0.99)
        #expect(report.cost > 0)
    }

    @Test func tasteReviewRecomposesACopyWritesSheetsAndScoresVerdicts() async throws {
        let tmp = try TempDirectory(); defer { tmp.remove() }
        let folder = try tmp.sub("trip")
        for i in 0..<12 {
            var exif = FixtureFactory.Exif()
            exif.date = String(format: "2026:05:29 %02d:10:00", 8 + i)
            exif.orientation = i % 3 == 0 ? 6 : 1
            try FixtureFactory.writeScene(to: folder.appending(path: String(format: "IMG_%04d.jpg", i)), scene: i, exif: exif)
        }
        let cache = tmp.url.appending(path: "cache")
        var options = RunOptions(folder: folder, runsDirectory: tmp.url.appending(path: "runs"), cacheDirectory: cache, consent: true)
        options.aspect = .portrait4x5
        let store = try await RunPipeline.live(options: options, client: ResponsesClient(transport: FakeModel(), sleep: { _ in }),
                                               log: { _ in }).run(options)
        #expect(FileManager.default.fileExists(atPath: store.url(VisualDistances.file).path))
        let original = try Data(contentsOf: store.url("plans/director.json"))

        let out = tmp.url.appending(path: "taste")
        let markdown = try TasteCommand.review(runDirectories: [store.root], source: folder, out: out, cache: cache)
        #expect(markdown.contains("# Taste review"))
        #expect(try Data(contentsOf: store.url("plans/director.json")) == original, "the stored run is never modified")
        let reviews = try JSONCoding.decoder.decode([TasteCommand.RunReview].self, from: Data(contentsOf: out.appending(path: "taste.json")))
        let review = try #require(reviews.first)
        #expect(!review.after.isEmpty && review.after.map(\.option) == review.before.map(\.option))
        for option in review.after {
            #expect(FileManager.default.fileExists(atPath: out.appending(path: option.sheet).path))
            #expect(FileManager.default.fileExists(atPath: out.appending(path: String(option.sheet.dropLast(4)) + ".critic.jpg").path))
            #expect(option.coverage.count == option.slides)
        }

        let designed = review.after.filter { $0.option != CarouselPlan.baselineID }.map(\.option)
        let run = store.root.lastPathComponent
        for (index, option) in designed.enumerated() {
            try TasteCommand.verdict(directory: out, run: run, option: option, stage: "after", rating: index == 0 ? "yes" : "no",
                                     tags: index == 0 ? [] : ["lone-card"], note: nil, rater: "claude")
        }
        try TasteCommand.verdict(directory: out, run: run, option: designed[0], stage: "after", rating: "almost",
                                 tags: [], note: "re-judged", rater: "claude")
        let summary = try TasteCommand.summary(directory: out)
        #expect(summary.contains("after: \(designed.count) designed options"), "a re-judged option replaces its verdict")
        #expect(summary.contains("almost 1"))

        // The rating page lists every designed option at both stages and shows other raters only on reveal.
        let page = try String(contentsOf: TasteCommand.page(directory: out, rater: "owner"), encoding: .utf8)
        for option in review.after where option.option != CarouselPlan.baselineID {
            #expect(page.contains(option.sheet.replacingOccurrences(of: "/", with: "\\/")) || page.contains(option.sheet))
        }
        #expect(!page.contains("sheets\\/after-\(CarouselPlan.baselineID)") && !page.contains("sheets/after-\(CarouselPlan.baselineID)"))
        #expect(page.contains("claude: almost"), "other raters' verdicts are available behind the reveal")
        #expect(!page.contains("__DATA__"))
        #expect(page.contains("Slides that are off") && page.contains(#""slides":"#), "the rater can mark which slides are off")

        // What the page downloads: millisecond-free ISO dates and a null note when none was written.
        let download = out.appending(path: "verdicts-owner.json")
        func writeDownload(_ rating: String) throws {
            let items = designed.map { option in
                #"{"runID":"\#(run)","option":"\#(option)","stage":"after","rating":"\#(rating)","tags":["weak-cover"],"note":null,"rater":"owner","decidedAt":"2026-11-05T08:00:00Z","criticCost":1.5\#(rating == "yes" ? #","offSlides":[2]"# : "")}"#
            }
            try Data("[\(items.joined(separator: ","))]".utf8).write(to: download)
        }
        try writeDownload("no")
        #expect(try TasteCommand.importVerdicts(directory: out, file: download) == designed.count)
        try writeDownload("yes")
        _ = try TasteCommand.importVerdicts(directory: out, file: download)
        // Ratings saved before slides could be marked still import; new ones keep the marked slides.
        #expect(try String(contentsOf: out.appending(path: "verdicts.json"), encoding: .utf8).contains("offSlides"))
        let owner = try TasteCommand.summary(directory: out, rater: "owner")
        #expect(owner.contains("after: \(designed.count) designed options · yes \(designed.count) · almost 0 · no 0"),
                "re-importing replaces the owner's earlier marks")
        #expect(owner.contains("weak-cover \(designed.count)"))
        #expect(try TasteCommand.summary(directory: out, rater: "claude").contains("almost 1"), "other raters are untouched")
        // A regenerated page asks the owner only for sheets they have not judged yet.
        let rest = try String(contentsOf: TasteCommand.page(directory: out, rater: "owner"), encoding: .utf8)
        let after = review.after.first { $0.option != CarouselPlan.baselineID }!.sheet
        let before = review.before.first { $0.option != CarouselPlan.baselineID }!.sheet
        #expect(!rest.contains(after.replacingOccurrences(of: "/", with: "\\/")) && !rest.contains(after))
        // The unjudged before sheet is asked for only when the loop changed the option.
        let changed = try Data(contentsOf: out.appending(path: before)) != Data(contentsOf: out.appending(path: after))
        #expect((rest.contains(before.replacingOccurrences(of: "/", with: "\\/")) || rest.contains(before)) == changed)

        // Lone cards are matted in their photo's tone, and the rendered slide shows it at the edge.
        for option in designed {
            let folder = out.appending(path: "\(run)/layouts/\(option)")
            for file in try FileManager.default.contentsOfDirectory(atPath: folder.path).filter({ $0.hasSuffix(".json") }).sorted() {
                let slide = try JSONCoding.decoder.decode(ResolvedSlide.self, from: Data(contentsOf: folder.appending(path: file)))
                let photos = slide.elements.filter { $0.kind == .photo && $0.assetID != nil }
                #expect(!(photos.count == 1 && Ground.isBlank(slide.background) && TasteCritic.coverage(photos) < TasteCritic.Weights.blankCoverage),
                        "\(option) \(file) floats one photo on a blank page")
                guard slide.background.hasPrefix("tone:"), slide.background.hasSuffix(":deep") else { continue }
                let png = out.appending(path: "\(run)/slides/\(option)/\(file.replacingOccurrences(of: ".json", with: ".png"))")
                let image = try #require(CGImageSourceCreateWithURL(png as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
                var pixel = [UInt8](repeating: 0, count: 4)
                let ctx = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
                ctx.draw(image.cropping(to: CGRect(x: 2, y: 2, width: 1, height: 1))!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                #expect(pixel.prefix(3).allSatisfy { $0 < 90 }, "\(option) \(file): a deep mat, not white")
            }
        }

        // The look: one ground for every slide that shows background, no date captions, and the
        // owner's rules hold on every recomposed option.
        for option in designed {
            let folder = out.appending(path: "\(run)/layouts/\(option)")
            let slides = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }.sorted().map {
                try JSONCoding.decoder.decode(ResolvedSlide.self, from: Data(contentsOf: folder.appending(path: $0)))
            }
            let open = slides.filter { TasteCritic.coverage($0.elements.filter { $0.kind == .photo && $0.assetID != nil }) < 0.985 }
            #expect(Set(open.map(\.background)).count <= 1, "\(option): one ground")
            #expect(!slides.contains { $0.elements.contains { $0.textRole == "caption" } }, "\(option): no date captions")
        }
        let contract = try TasteCommand.contract(directory: out)
        // The fake planner repeats its photos across options; the selection rules judge a real planner.
        #expect(contract.layoutFailures == 0, "\(contract.markdown)")
        #expect(contract.markdown.contains("after: \(designed.count) designed options"))

        // The taste profile: what was exported is kept, what was taken out is cut, a run counts
        // once, and the ranker's user signal follows.
        let layoutFolder = out.appending(path: "\(run)/layouts/\(designed[0])")
        let used = try FileManager.default.contentsOfDirectory(atPath: layoutFolder.path).filter { $0.hasSuffix(".json") }.sorted().flatMap {
            try JSONCoding.decoder.decode(ResolvedSlide.self, from: Data(contentsOf: layoutFolder.appending(path: $0)))
                .elements.compactMap { $0.kind == .photo ? $0.assetID : nil }
        }
        let keptIDs = Array(used.dropLast()), cutID = try #require(used.last)
        let log = InteractionLog(url: store.url("interaction-events.jsonl"))
        func event(_ name: String, assets: [AssetID]?, before: [String]?) -> InteractionEvent {
            InteractionEvent(eventID: UUID().uuidString, runID: run, timestamp: Date(), event: name, conceptID: designed[0],
                             slideIndex: nil, assetIDs: assets, before: before, after: nil, source: "participant")
        }
        try log.append(event("slide_removed", assets: [cutID], before: ["9", cutID.rawValue]))
        try log.append(event("design_exported", assets: keptIDs, before: nil))
        var profile = TasteProfile()
        let learned = profile.learn(runDirectory: store.root), again = profile.learn(runDirectory: store.root)
        #expect(learned && !again, "a run is counted once")
        #expect(profile.traits.values.reduce(0) { $0 + $1.cut } > 0 && profile.traits.values.reduce(0) { $0 + $1.kept } > 0)
        let profileURL = tmp.url.appending(path: "taste-profile.json")
        try profile.save(profileURL)
        #expect(TasteProfile.load(profileURL) == profile)
        var loved = TasteProfile(); loved.count(kept: [["people:one"], ["people:one"], ["people:one"]], cut: [["people:crowd"], ["people:crowd"]])
        #expect(loved.signal(for: ["people:one"]) > 0.5 && loved.signal(for: ["people:crowd"]) < 0.5)
        #expect(loved.signal(for: ["people:none"]) == 0.5, "no evidence, no leaning")

        // A/B: the same option from two reviews, stacked blind; picks and slide cuts import and summarise.
        let second = tmp.url.appending(path: "taste-b")
        try FileManager.default.copyItem(at: out, to: second)
        let abURL = try TasteCommand.ab(out, second, out: tmp.url.appending(path: "ab"), rater: "owner")
        let abPage = try String(contentsOf: abURL, encoding: .utf8)
        #expect(!abPage.contains("__DATA__") && abPage.contains("\"pairs\""))
        for option in designed {
            #expect(FileManager.default.fileExists(atPath: tmp.url.appending(path: "ab/ab/\(run)-\(option)-a.jpg").path))
            #expect(FileManager.default.fileExists(atPath: tmp.url.appending(path: "ab/ab/\(run)-\(option)-b.jpg").path))
        }
        let picks = designed.enumerated().map { index, option in
            #"{"runID":"\#(run)","option":"\#(option)","a":"taste","b":"taste-b","winner":"\#(index == 0 ? "b" : "same")","cutsA":[1],"cutsB":[],"note":null,"rater":"owner","decidedAt":"2026-11-07T08:00:00Z"}"#
        }
        let pickFile = tmp.url.appending(path: "preferences-owner.json")
        try Data("[\(picks.joined(separator: ","))]".utf8).write(to: pickFile)
        #expect(try TasteCommand.importVerdicts(directory: out, file: pickFile) == designed.count)
        _ = try TasteCommand.importVerdicts(directory: out, file: pickFile)
        let abSummary = try TasteCommand.summary(directory: out, rater: "owner")
        #expect(abSummary.contains("A/B taste-b vs taste: taste-b 1 · taste 0 · same \(designed.count - 1) (of \(designed.count))"),
                "re-importing replaces the earlier picks")
        #expect(abSummary.contains("slides marked to cut: taste \(designed.count), taste-b 0"))
    }
}
