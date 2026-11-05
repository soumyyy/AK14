@testable import CLI
import Core
import Director
import Foundation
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

        // What the page downloads: millisecond-free ISO dates and a null note when none was written.
        let download = out.appending(path: "verdicts-owner.json")
        func writeDownload(_ rating: String) throws {
            let items = designed.map { option in
                #"{"runID":"\#(run)","option":"\#(option)","stage":"after","rating":"\#(rating)","tags":["weak-cover"],"note":null,"rater":"owner","decidedAt":"2026-11-05T08:00:00Z","criticCost":1.5}"#
            }
            try Data("[\(items.joined(separator: ","))]".utf8).write(to: download)
        }
        try writeDownload("no")
        #expect(try TasteCommand.importVerdicts(directory: out, file: download) == designed.count)
        try writeDownload("yes")
        _ = try TasteCommand.importVerdicts(directory: out, file: download)
        let owner = try TasteCommand.summary(directory: out, rater: "owner")
        #expect(owner.contains("after: \(designed.count) designed options · yes \(designed.count) · almost 0 · no 0"),
                "re-importing replaces the owner's earlier marks")
        #expect(owner.contains("weak-cover \(designed.count)"))
        #expect(try TasteCommand.summary(directory: out, rater: "claude").contains("almost 1"), "other raters are untouched")
    }
}
