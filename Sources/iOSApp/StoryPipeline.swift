import Analysis
import Core
import Director
import Foundation
import Render

struct StoryOption: Identifiable, Sendable {
    let id: String
    let title: String
    var slides: [URL]
    let generationMode: GenerationMode
    var runDirectory: URL
    let sourceFolder: URL
    /// True when AI was asked to score the photos. With `generationMode == .photosOnly` it did not answer, and the
    /// options screen says so; someone who left AI off is not told anything.
    var modelAssistRequested = false
    /// One line on the look.
    let blurb: String

    enum GenerationMode: String, Codable, Sendable { case photosOnly, modelDirected }
}

/// Runs `StoryEngine` on an import: analyse the photos, optionally ask a model how good each one is, make the looks
/// and draw their covers. A ResponsesClient is injected by the app; it is never created from an embedded credential.
struct StoryPipeline: Sendable {
    let responsesClient: ResponsesClient?
    init(responsesClient: ResponsesClient? = nil) { self.responsesClient = responsesClient }

    func run(folder: URL, modelAssist: Bool, importDuration: Double = 0,
             eventAssetIDs: Set<AssetID>? = nil, storyHint: String? = nil,
             eventSegments: [EventSegment]? = nil,
             occasionResult: OccasionSplitter.Result? = nil,
             exactSet: Bool = false, keepOrder: Bool = false, handPicked: Set<AssetID> = [],
             progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> [StoryOption] {
        let clock = ContinuousClock()
        var timings: [StageTiming] = []
        if let occasionResult { timings.append(StageTiming(stage: "occasion_split", seconds: occasionResult.call.latencySeconds)) }
        var stageStart = clock.now
        func finish(_ stage: String, extra: Double = 0) {
            timings.append(StageTiming(stage: stage, seconds: extra + (clock.now - stageStart).seconds)); stageStart = clock.now
        }
        let ingest = try await FolderIngester().ingest(folder: folder, options: IngestOptions())
        finish("import", extra: importDuration)
        let events = exactSet ? [] : (eventSegments ?? EventSegmenter.segment(ingest.photos))
        // Imports are named photo-0000, photo-0001, … in the order they were chosen.
        let photos = exactSet ? ingest.photos.sorted { ($0.sourceRelativePaths.first ?? "") < ($1.sourceRelativePaths.first ?? "") }
            : ingest.photos.filter { handPicked.contains($0.assetID) || eventAssetIDs?.contains($0.assetID) ?? true }
        guard !photos.isEmpty else { throw PipelineFailure.noPhotos }
        let photoByID = Dictionary(uniqueKeysWithValues: photos.map { ($0.assetID, $0) })
        let support = try Self.applicationSupport()
        let cacheRoot = support.appending(path: "analysis-cache", directoryHint: .isDirectory)
        let thumbnailer = Thumbnailer(cacheRoot: cacheRoot)

        // 1. Look at every photo, on the device. One seen before is not looked at again.
        let analyzer = VisionAnalyzer(cacheRoot: cacheRoot)
        let seen = AnalysisCache(root: cacheRoot, analyzerVersion: "\(VisionAnalyzer.version)+\(Thumbnailer.version)")
        let counter = StageProgress(), total = photos.count
        progress("Looking at your photos · 0 of \(total)")
        let analysed = await photos.asyncMap(limit: 3) { photo -> PhotoFeatures? in
            guard !Task.isCancelled else { return nil }
            var features = seen.load(sha: photo.contentSHA256)
            if features == nil, let thumbnail = try? thumbnailer.thumbnail(sha: photo.contentSHA256, source: folder.appending(path: photo.sourceRelativePaths[0]), tier: .analysis) {
                features = await analyzer.analyze(photo, thumbnailURL: thumbnail)
                if let features, features.failures.isEmpty { try? seen.store(features, sha: photo.contentSHA256) }
            }
            progress("Looking at your photos · \(await counter.advance()) of \(total)")
            return features
        }.compactMap { $0 }
        try Task.checkCancellation()
        finish("analysis")

        // 2. Keep the photos somebody took and find the moments in them.
        let features = Dictionary(uniqueKeysWithValues: analysed.map { ($0.assetID, $0) })
        let index = FeaturePrintIndex(cacheRoot: cacheRoot, features: features)
        let runID = RunID.make(now: Date())
        var options = StoryEngine.Options()
        options.exact = exactSet; options.keepOrder = keepOrder; options.required = handPicked
        options.seed = SeededRandom.seed(runID, "styles")
        // What this person kept and cut in earlier carousels leans the choice toward their taste.
        let taste = TasteProfile.load(Self.tasteProfileURL(support))
        if !taste.isEmpty { options.reduction.taste = taste }
        var engine = StoryEngine(photos: photos, features: features, options: options, distance: index.distance)
        finish("reduction")

        // 3. Ask a model how good each photo is, when AI is on. The looks are made either way.
        var warnings: [String] = [], calls = occasionResult.map { [$0.call] } ?? [], scored = false
        let asksModel = modelAssist && responsesClient != nil && !engine.toScore.isEmpty
        if asksModel, let client = responsesClient {
            progress("Choosing the best photos…")
            let ids = engine.toScore, dates = ids.compactMap { photoByID[$0]?.metadata.capturedAt }
            let days = dates.min().flatMap { first in dates.max().map { Int($0.timeIntervalSince(first) / 86_400) + 1 } }
            let cards = ids.compactMap { id -> CandidateCard? in
                guard let photo = photoByID[id], let url = try? thumbnailer.thumbnail(sha: photo.contentSHA256, source: folder.appending(path: photo.sourceRelativePaths[0]), tier: .triage) else { return nil }
                return CandidateCard(assetID: id, summary: Self.summary(photo, features[id], from: dates.min()), capturedAt: photo.metadata.capturedAt,
                                     triageJPEG: try? Data(contentsOf: url), planningJPEG: nil)
            }
            let output = await ArtDirector.score(cards, client: client, label: "a personal event", dateSpan: days.map { $0 == 1 ? "a single day" : "\($0) days" } ?? "duration unknown", brief: storyHint)
            try Task.checkCancellation()
            engine.apply(output.triage)
            scored = !output.triage.isEmpty; calls += output.calls; warnings += output.warnings
            finish("director")
        }

        // 4. Tell the story, lay it out in every look, and let the judge choose which to show.
        progress("Designing your carousels…")
        let (story, looks) = engine.make()
        guard !looks.isEmpty else { throw PipelineFailure.nothingFits(photos.count) }
        finish("styles")

        let runsRoot = support.appending(path: "runs", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: runsRoot, withIntermediateDirectories: true)
        let staging = runsRoot.appending(path: ".staging-\(runID)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        var completed = false
        defer { if !completed { try? FileManager.default.removeItem(at: staging) } }
        let store = RunStore.open(staging)
        try store.write(ingest.photos.map { $0.redactingLocation() }, to: "input-index.json")
        try store.write(analysed, to: "cache/features.json")
        try store.write(engine.reduction, to: "cache/reduction.json")
        // Kept so a look can be laid out again, differently, from the editor.
        try store.write(story, to: StyleStory.file)
        // Only the import's own ID: stored artifacts never hold a path on this device.
        try store.writeText(folder.lastPathComponent, to: "source-import-id.txt")
        if let occasionResult {
            try store.write(JSONValue.object([("request", occasionResult.exchange.request), ("response", occasionResult.exchange.response ?? .null)]), to: "llm/0-occasion-split.json")
        }

        // 5. Draw the covers. The first look opens at once, so all of it is drafted; the others are drawn when opened.
        let finalRoot = runsRoot.appending(path: runID, directoryHint: .isDirectory)
        var made: [StoryOption] = []
        for (offset, look) in looks.enumerated() {
            try Task.checkCancellation()
            progress("Making your covers · \(offset + 1) of \(looks.count)")
            let id = look.document.id
            let slides = try await Self.renderDrafts(look.document, photos: photoByID, folder: folder, thumbnailer: thumbnailer, whole: offset == 0,
                                                     directory: staging.appending(path: "slides/\(id)", directoryHint: .isDirectory))
            try store.write(look.document, to: "documents/\(id).json")
            try store.write(look.document, to: "documents/originals/\(id).json")
            made.append(StoryOption(id: id, title: look.style.name, slides: slides.map { finalRoot.appending(path: "slides/\(id)/\($0.lastPathComponent)") },
                                    generationMode: scored ? .modelDirected : .photosOnly, runDirectory: finalRoot, sourceFolder: folder,
                                    modelAssistRequested: asksModel, blurb: look.style.blurb))
        }
        finish("render")

        var manifest = RunManifest(runID: runID, createdAt: Date(), sourceFolderLabel: folder.lastPathComponent)
        manifest.photoCount = photos.count
        manifest.exactSet = exactSet; manifest.keepOrder = keepOrder
        manifest.events = events.map(EventSegmentSummary.init)
        manifest.chosenEvent = eventAssetIDs.flatMap { ids in events.first { Set($0.assetIDs) == ids }?.index }
        manifest.storyHint = storyHint
        manifest.aspectRatio = story.aspect
        manifest.stageTimings = timings; manifest.warnings = warnings
        manifest.directorStatus = scored ? "ok" : "skipped: photos only"
        manifest.providerCalls = calls
        manifest.totalEstimatedCost = calls.reduce(0) { $0 + $1.estimatedCost }
        manifest.completedAt = Date()
        try store.write(manifest, to: "manifest.json")
        try FileManager.default.moveItem(at: staging, to: finalRoot)
        completed = true
        return made
    }

    /// One line of facts a model gets beside each small picture. No names, places or dates.
    private static func summary(_ photo: PhotoRecord, _ features: PhotoFeatures?, from start: Date?) -> String {
        var parts = [photo.orientation.rawValue]
        if let date = photo.metadata.capturedAt, let start { parts.append("day \(max(1, Int(date.timeIntervalSince(start) / 86_400) + 1))") }
        if let labels = features?.labels.prefix(3).map(\.identifier), !labels.isEmpty { parts.append(labels.joined(separator: ", ")) }
        if let faces = features?.faces.count, faces > 0 { parts.append(faces == 1 ? "1 face" : "\(faces) faces") }
        return parts.joined(separator: " · ")
    }

    private static func renderDrafts(_ document: CanvasDocument, photos: [AssetID: PhotoRecord], folder: URL, thumbnailer: Thumbnailer, whole: Bool,
                                     directory: URL) async throws -> [URL] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var bare = document
        bare.layers = []
        let pages = bare
        let drawn = await Array(0..<document.slideCount).asyncMap(limit: 3) { slide -> Result<URL, Error> in
            Result {
                let shown = slide == 0 || whole
                let image = try DocumentRenderer().previewSlide(shown ? document : pages, slide: slide, scale: slide == 0 ? 0.5 : shown ? 0.3 : 0.1, photos: photos) { photo in
                    let original = folder.appending(path: photo.sourceRelativePaths[0])
                    return (try? thumbnailer.thumbnail(sha: photo.contentSHA256, source: original, tier: slide == 0 ? .display : .analysis)) ?? original
                }
                let url = directory.appending(path: String(format: "slide-%02d.jpg", slide + 1))
                try DocumentRenderer.writeJPEG(image, to: url)
                return url
            }
        }
        return try drawn.map { try $0.get() }
    }

    static func deleteRun(for option: StoryOption) throws {
        let support = try applicationSupport()
        let runsRoot = support.appending(path: "runs", directoryHint: .isDirectory).standardizedFileURL
        let importsRoot = support.appending(path: "imports", directoryHint: .isDirectory).standardizedFileURL
        let runDirectory = option.runDirectory.standardizedFileURL
        let sourceFolder = option.sourceFolder.standardizedFileURL
        guard runDirectory.deletingLastPathComponent() == runsRoot,
              sourceFolder.deletingLastPathComponent() == importsRoot else { return }
        try FileManager.default.removeItem(at: runDirectory)
        try FileManager.default.removeItem(at: sourceFolder)
    }

    static func cleanupStaleStaging() {
        guard let support = try? applicationSupport() else { return }
        let runsRoot = support.appending(path: "runs", directoryHint: .isDirectory)
        guard let entries = try? FileManager.default.contentsOfDirectory(at: runsRoot, includingPropertiesForKeys: nil) else { return }
        for entry in entries where entry.lastPathComponent.hasPrefix(".staging-") {
            try? FileManager.default.removeItem(at: entry)
        }
    }

    static func tasteProfileURL(_ support: URL) -> URL { support.appending(path: "taste-profile.json") }

    /// Counts an exported run into the taste profile. Best effort: a missing log changes nothing.
    static func learnTaste(from runDirectory: URL) {
        guard let support = try? applicationSupport() else { return }
        let url = tasteProfileURL(support)
        var profile = TasteProfile.load(url)
        if profile.learn(runDirectory: runDirectory) { try? profile.save(url) }
    }

    static func applicationSupport() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let url = base.appending(path: "AK14", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private enum PipelineFailure: LocalizedError {
        case noPhotos, nothingFits(Int)
        var errorDescription: String? {
            switch self {
            case .noPhotos: "No readable photos were found in the import."
            case .nothingFits(let count): "No design can hold all \(count) photos in 20 slides. Pick fewer, or let AK14 choose."
            }
        }
    }
}

private actor StageProgress {
    private var completed = 0
    func advance() -> Int { completed += 1; return completed }
}

private extension Array where Element: Sendable {
    func asyncMap<T: Sendable>(limit: Int, _ transform: @escaping @Sendable (Element) async -> T) async -> [T] {
        await withTaskGroup(of: (Int, T).self) { group in
            var next = 0
            var values = [T?](repeating: nil, count: count)
            for _ in 0..<Swift.min(limit, count) {
                let index = next; next += 1
                group.addTask { (index, await transform(self[index])) }
            }
            while let (index, value) = await group.next() {
                values[index] = value
                if next < count {
                    let index = next; next += 1
                    group.addTask { (index, await transform(self[index])) }
                }
            }
            return values.map { $0! }
        }
    }
}
