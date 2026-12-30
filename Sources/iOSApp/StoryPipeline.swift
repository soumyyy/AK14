import Analysis
import Core
import Director
import Foundation
import Render

struct StoryOption: Identifiable, Sendable {
    let id: String
    let title: String
    let slides: [URL]
    let stylePackPin: StylePackPin
    let generationMode: GenerationMode
    let runDirectory: URL
    let sourceFolder: URL
    /// True when the run attempted model-assisted planning (the caller asked for it and a client was
    /// configured). Combined with `generationMode == .photosOnly`, this means the AI produced nothing
    /// usable — the fallback banner shows only in that case, not when the owner simply left AI off.
    var modelAssistRequested: Bool = false
    /// One line on the look, for options made by the style library.
    var blurb: String?
    var tone: CarouselStyle.Tone?

    enum GenerationMode: String, Codable, Sendable { case photosOnly, modelDirected }
}

/// Mobile orchestration around the same local analysis, reduction, composition and render stages as the CLI.
/// A ResponsesClient is injected by the app when available; it is never created from an embedded credential.
struct StoryPipeline: Sendable {
    let responsesClient: ResponsesClient?
    let stylePackProvider: (@Sendable () async throws -> LoadedStylePack)?

    init(responsesClient: ResponsesClient? = nil,
         stylePackProvider: (@Sendable () async throws -> LoadedStylePack)? = nil) {
        self.responsesClient = responsesClient
        self.stylePackProvider = stylePackProvider
    }

    func run(folder: URL, modelAssist: Bool, importDuration: Double = 0,
             eventAssetIDs: Set<AssetID>? = nil, storyHint: String? = nil,
             eventSegments: [EventSegment]? = nil,
             occasionResult: OccasionSplitter.Result? = nil,
             exactSet: Bool = false, keepOrder: Bool = false, briefChoosesOccasion: Bool = false,
             progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> [StoryOption] {
        let clock = ContinuousClock()
        var timings: [StageTiming] = []
        if let occasionResult { timings.append(StageTiming(stage: "occasion_split", seconds: occasionResult.call.latencySeconds)) }
        var stageStart = clock.now
        let ingest = try await FolderIngester().ingest(folder: folder, options: IngestOptions())
        timings.append(StageTiming(stage: "import", seconds: importDuration + (clock.now - stageStart).seconds))
        guard !ingest.photos.isEmpty else { throw PipelineFailure.noPhotos }
        let events = exactSet ? [] : (eventSegments ?? EventSegmenter.segment(ingest.photos))
        let chosenEvent = eventAssetIDs.flatMap { ids in events.first { Set($0.assetIDs) == ids }?.index }
        // FolderIngester intentionally returns a stable identity-sorted result. For an explicit
        // keep-order request, recover the caller's sequence from the ordered import filenames
        // (the Share Extension writes photo-0000, photo-0001, … in selection order).
        let orderedExactPhotos = exactSet && keepOrder
            ? ingest.photos.sorted {
                ($0.sourceRelativePaths.first ?? "") < ($1.sourceRelativePaths.first ?? "")
            }
            : ingest.photos
        let photos = exactSet ? orderedExactPhotos : (eventAssetIDs.map { ids in ingest.photos.filter { ids.contains($0.assetID) } } ?? ingest.photos)
        guard !photos.isEmpty else { throw PipelineFailure.noPhotos }
        let photoByID = Dictionary(uniqueKeysWithValues: photos.map { ($0.assetID, $0) })
        let support = try Self.applicationSupport()
        let cacheRoot = support.appending(path: "analysis-cache", directoryHint: .isDirectory)
        let thumbnailer = Thumbnailer(cacheRoot: cacheRoot)
        progress("Preparing photo thumbnails · 0 of \(photos.count)")
        var analysisURLs: [(PhotoRecord, URL)] = []
        for (offset, photo) in photos.enumerated() {
            try Task.checkCancellation()
            let source = folder.appending(path: photo.sourceRelativePaths[0])
            let thumbnail = try thumbnailer.thumbnail(sha: photo.contentSHA256, source: source, tier: .analysis)
            analysisURLs.append((photo, thumbnail))
            progress("Preparing photo thumbnails · \(offset + 1) of \(photos.count)")
        }
        stageStart = clock.now
        let analyzer = VisionAnalyzer(cacheRoot: cacheRoot)
        progress("Analyzing photos on device · 0 of \(analysisURLs.count)")
        let analysisProgress = StageProgress()
        let totalAnalysis = analysisURLs.count
        let featuresList = await analysisURLs.asyncMap(limit: 3) { pair in
            let features = await analyzer.analyze(pair.0, thumbnailURL: pair.1)
            let completed = await analysisProgress.advance()
            progress("Analyzing photos on device · \(completed) of \(totalAnalysis)")
            return features
        }
        try Task.checkCancellation()
        timings.append(StageTiming(stage: "analysis", seconds: (clock.now - stageStart).seconds))
        stageStart = clock.now
        let features = Dictionary(uniqueKeysWithValues: featuresList.map { ($0.assetID, $0) })
        let index = FeaturePrintIndex(cacheRoot: cacheRoot, features: features)
        // What this person kept and cut in earlier carousels leans the shortlist toward their taste.
        var reductionConfig = ReductionConfig()
        let taste = TasteProfile.load(Self.tasteProfileURL(support))
        if !taste.isEmpty { reductionConfig.taste = taste }
        var reduction = ReductionResult.reduce(photos: photos, features: features, distance: index.distance, config: reductionConfig)
        if exactSet {
            let ranked = Dictionary(uniqueKeysWithValues: reduction.ranked.map { ($0.assetID, $0) })
            reduction.shortlist = photos.compactMap { ranked[$0.assetID] }
        }
        guard exactSet || !reduction.shortlist.isEmpty else { throw PipelineFailure.noUsablePhotos }
        timings.append(StageTiming(stage: "reduction", seconds: (clock.now - stageStart).seconds))

        let loadedStylePack = try await stylePackProvider?()
        let stylePack = try loadedStylePack?.stylePack ?? StylePackLoader.load()
        let stylePackPin = loadedStylePack?.pin ?? StylePackPin(id: stylePack.id, version: stylePack.version)
        let aspect = CarouselAspect.infer(from: photos)
        let runID = RunID.make(now: Date())
        let runsRoot = support.appending(path: "runs", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: runsRoot, withIntermediateDirectories: true)
        let stagingRoot = runsRoot.appending(path: ".staging-\(runID)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: stagingRoot, withIntermediateDirectories: false)
        let store = RunStore.open(stagingRoot)
        let runRoot = stagingRoot
        var completedRun = false
        defer {
            if !completedRun { try? FileManager.default.removeItem(at: runRoot) }
        }
        var warnings: [String] = []
        var plans: [CarouselPlan]
        var presentationOrder: [String]
        var visualDistances: [AssetPair: Double] = [:]
        let generationMode: StoryOption.GenerationMode
        // What the styles draw on: the model's scores and cover when there are any, the on-device ranking otherwise.
        var styleRanking = reduction.ranked
        var stylePreferred: Set<AssetID> = []
        var styleCover: AssetID?
        var providerCalls: [ProviderCallRecord] = occasionResult.map { [$0.call] } ?? []

        let designedLibrary: DesignedSetLibrary?
        do {
            let loaded = try StylePackLoader.loadDesignedSets()
            if let issue = loaded.validationError() {
                warnings.append("Designed layouts unavailable: \(issue)")
                designedLibrary = nil
            } else { designedLibrary = loaded }
        } catch {
            warnings.append("Designed layouts unavailable: \(error.localizedDescription)")
            designedLibrary = nil
        }
        // The app lays out photos only on pages AK14 drew. The imported catalogue stays out of what people post.
        _ = designedLibrary
        let vocabulary: [DesignedSet] = []
        let pages = (try? StylePackLoader.loadDesignedSets(file: "authored-pages"))?.vocabulary(for: aspect) ?? []

        stageStart = clock.now
        if modelAssist, let client = responsesClient {
            progress("Preparing a private photo summary for the model…")
            let candidates = exactSet ? [] : reduction.triageCandidates(photos: photos, features: features,
                                                                         everyMoment: modelAssist)
            let candidateIDs = exactSet ? photos.map(\.assetID) : candidates.map(\.assetID)
            async let triageURLsTask = thumbnailerURLs(candidateIDs, photos: photoByID, folder: folder, thumbnailer: thumbnailer,
                                                       tier: .triage, progressName: "Preparing triage thumbnails", progress: progress)
            async let planningURLsTask = thumbnailerURLs(candidateIDs, photos: photoByID, folder: folder, thumbnailer: thumbnailer,
                                                         tier: .planning, progressName: "Preparing planning thumbnails", progress: progress)
            let (triageURLs, planningURLs) = try await (triageURLsTask, planningURLsTask)
            let eventStart = candidateIDs.compactMap { photoByID[$0]?.metadata.capturedAt }.min()
            let cards = candidateIDs.compactMap { id -> CandidateCard? in
                guard let photo = photoByID[id] else { return nil }
                let relativeDay: String
                if let date = photo.metadata.capturedAt, let start = eventStart {
                    relativeDay = "day \(max(1, Int(date.timeIntervalSince(start) / 86_400) + 1))"
                } else { relativeDay = "day unknown" }
                var summary = [photo.orientation.rawValue,
                    ShapeClass.of(aspect: Double(photo.pixelWidth) / Double(max(photo.pixelHeight, 1))).rawValue,
                    relativeDay]
                if let labels = features[id]?.labels.prefix(3).map(\.identifier), !labels.isEmpty {
                    summary.append(labels.joined(separator: ", "))
                }
                if let faces = features[id]?.faces, !faces.isEmpty {
                    summary.append(faces.count == 1 ? "1 face" : "\(faces.count) faces")
                }
                let photoSummary = summary.joined(separator: " · ")
                return CandidateCard(assetID: id, summary: photoSummary,
                                     capturedAt: photo.metadata.capturedAt,
                                     triageJPEG: triageURLs[id].flatMap { try? Data(contentsOf: $0) },
                                     planningJPEG: planningURLs[id].flatMap { try? Data(contentsOf: $0) })
            }
            let poolCount = min(candidates.count, max(8, min(30, candidates.count / 2)))
            let reductionConfig = reduction.config
            let candidatePhotos = photoByID
            let poolSelector: @Sendable ([AssetID: TriageScore]) -> [AssetID] = { triage in
                if exactSet { return keepOrder ? photos.map(\.assetID) : candidateIDs }
                return DiversitySelector.selectPlanningPool(ranked: candidates, triage: triage, target: poolCount,
                                                     photos: candidatePhotos, features: features, distance: index.distance,
                                                     config: reductionConfig).map(\.assetID)
            }
            let dateSpan: String
            var spanDays: Int?
            let dates = candidateIDs.compactMap { photoByID[$0]?.metadata.capturedAt }
            if let first = dates.min(), let last = dates.max() {
                let days = Int(last.timeIntervalSince(first) / 86_400) + 1
                dateSpan = days == 1 ? "a single day" : "\(days) days"
                spanDays = days
            } else { dateSpan = "duration unknown" }
            var context = CompositionContext(aspect: aspect, photos: photoByID, features: features, triage: [:],
                                             flagged: [], sequenceIntent: [:], stylePack: stylePack, maxSlides: nil,
                                             exactSet: exactSet, keepOrder: keepOrder, storyHint: modelAssist ? storyHint : nil,
                                             vocabulary: vocabulary, pages: pages)
            context.visualDistances = index.distances(among: candidateIDs)
            visualDistances = context.visualDistances
            progress("Building options…")
            var directorInput = DirectorInput(storyLabel: "a personal event", dateSpan: dateSpan, requestedSlides: nil,
                              shortlist: cards, selectPool: poolSelector, composition: context, runID: runID,
                              storyHint: modelAssist ? storyHint : nil,
                              allowMultiEventRecap: !exactSet && eventSegments.map { $0.count > 1 } == true && eventAssetIDs == nil && !briefChoosesOccasion,
                              exactSet: exactSet, keepOrder: keepOrder)
            directorInput.days = spanDays
            if exactSet { directorInput.maxPlanningImages = cards.count }
            let output = await ArtDirector(client: client, stylePack: stylePack).direct(directorInput)
            guard !output.plans.isEmpty else { throw PipelineFailure.directorProducedNoPlans }
            providerCalls += output.calls
            let adjusted = exactSet ? [] : CandidateRanker.applyTriage(candidates, triage: output.triage, config: reductionConfig)
            let adjustedByID = Dictionary(uniqueKeysWithValues: adjusted.map { ($0.assetID, $0) })
            reduction.planningPool = output.pool.compactMap { adjustedByID[$0] }
            reduction.funnel.shortlisted = candidateIDs.count
            reduction.funnel.triaged = output.triage.count
            reduction.funnel.planningPool = output.pool.count
            styleRanking = adjusted.isEmpty ? reduction.ranked : adjusted
            stylePreferred = Set(output.pool)
            styleCover = output.plans.first { !$0.isBaseline }?.slides.first?.photos.first?.assetID
            plans = output.plans
            presentationOrder = output.presentationOrder.isEmpty ? output.plans.map(\.id) : output.presentationOrder
            warnings = output.warnings
            let elapsed = (clock.now - stageStart).seconds
            let modelSeconds = output.calls.reduce(0) { $0 + $1.latencySeconds }
            timings.append(StageTiming(stage: "director", seconds: min(elapsed, modelSeconds)))
            timings.append(StageTiming(stage: "composition", seconds: max(0, elapsed - modelSeconds)))
            generationMode = output.plans.contains { !$0.isBaseline } ? .modelDirected : .photosOnly
        } else {
            progress("Composing local options…")
            let exactRankedIDs = reduction.ranked.map(\.assetID)
            let rankedThenRemaining = exactRankedIDs + photos.map(\.assetID).filter { !Set(exactRankedIDs).contains($0) }
            let ordered = exactSet ? (keepOrder ? photos.map(\.assetID) : rankedThenRemaining)
                : Array(reduction.shortlist.map(\.assetID).prefix(10))
            let spine = SelectionSpine(orderedAssetIDs: ordered,
                                       sequenceIntent: ordered.indices.map { index in
                                           index == 0 ? .opener : index == ordered.count - 1 ? .closer : .build
                                       },
                                       rationale: [])
            var context = CompositionContext(aspect: aspect, photos: photoByID, features: features, triage: [:],
                                             flagged: [], sequenceIntent: Dictionary(uniqueKeysWithValues: zip(ordered, spine.sequenceIntent)),
                                             stylePack: stylePack, maxSlides: nil, exactSet: exactSet, keepOrder: keepOrder,
                                             vocabulary: vocabulary, pages: pages)
            context.visualDistances = index.distances(among: ordered)
            visualDistances = context.visualDistances
            let set = ComposerEngine.composeSet(directions: [], spine: spine, context: context, runID: runID)
            plans = set.plans
            timings.append(StageTiming(stage: "director", seconds: 0))
            timings.append(StageTiming(stage: "composition", seconds: (clock.now - stageStart).seconds))
            presentationOrder = set.presentationOrder
            warnings = set.warnings
            generationMode = .photosOnly
        }

        try store.write(ingest.photos.map { $0.redactingLocation() }, to: "input-index.json")
        try store.write(featuresList, to: "cache/features.json")
        try store.write(reduction, to: "cache/reduction.json")
        try store.write(VisualDistances.records(visualDistances), to: VisualDistances.file)
        try store.write(stylePack, to: "style-pack.json")
        try store.write(stylePackPin, to: "style-pack-pin.json")
        try store.write(aspect, to: "aspect.json")
        // Imports live under this app's Application Support; keep only the relative import ID in
        // the run so its stored artifacts never expose a device-specific absolute path.
        try store.writeText(folder.lastPathComponent, to: "source-import-id.txt")
        try store.write(plans, to: "plans/options.json")
        try store.write(presentationOrder, to: "plans/presentation-order.json")
        if let occasionResult {
            try store.write(JSONValue.object([("request", occasionResult.exchange.request),
                                              ("response", occasionResult.exchange.response ?? .null)]),
                            to: "llm/0-occasion-split.json")
        }

        stageStart = clock.now
        progress("Laying out your styles…")
        var request = StyleStoryBuilder.Request(photos: photos, features: features, ranked: styleRanking,
                                                aspect: aspect == .square ? .portrait4x5 : aspect)
        request.preferred = stylePreferred
        request.cover = styleCover
        request.keepOrder = exactSet && keepOrder
        request.seed = SeededRandom.seed(runID, "styles")
        if exactSet { request.exact = photos.map(\.assetID) }
        let story = StyleStoryBuilder.build(request, distance: index.distance)
        let looks = StyleLibrary.documents(for: story, exact: exactSet)
        // Kept so a look can be laid out again, differently, from the editor.
        try store.write(story, to: StyleStory.file)
        var styleSlides: [String: [URL]] = [:]
        for (offset, look) in looks.enumerated() {
            try Task.checkCancellation()
            progress("Making your covers · \(offset + 1) of \(looks.count)")
            let id = look.document.id
            // Covers are what gets browsed. The first look opens at once, so its other slides are drafted too; every
            // other look starts as its bare pages and is drawn when someone opens it. Drafting all of them kept
            // people waiting a minute for slides they never saw.
            styleSlides[id] = try await Self.renderDrafts(look.document, photos: photoByID, folder: folder, thumbnailer: thumbnailer, whole: offset == 0,
                                                          directory: runRoot.appending(path: "slides/\(id)", directoryHint: .isDirectory))
            try store.write(look.document, to: "documents/\(id).json")
            try store.write(look.document, to: "documents/originals/\(id).json")
        }
        timings.append(StageTiming(stage: "styles", seconds: (clock.now - stageStart).seconds))

        stageStart = clock.now
        var byID: [String: [URL]] = [:]
        var coverWords: [String: String] = [:]
        for (optionIndex, plan) in plans.enumerated() {
            try Task.checkCancellation()
            progress("Rendering option \(optionIndex + 1) of \(plans.count) · \(plan.slides.count) slides")
            let layout = LayoutContext(aspect: aspect, photos: photoByID, features: features, stylePack: stylePack,
                                       seed: ComposerEngine.layoutSeed(runID: runID, id: plan.id),
                                       vocabulary: plan.isBaseline ? [] : vocabulary,
                                       pages: plan.isBaseline ? [] : pages, keepOrder: keepOrder)
            let resolved = LayoutResolver.resolve(plan, context: layout)
            let directory = runRoot.appending(path: "slides/\(plan.id)", directoryHint: .isDirectory)
            let result = try CarouselRenderer().render(resolved, photos: photoByID, sourceFolder: folder,
                                                       outputDirectory: directory)
            guard result.failures.isEmpty, !result.names.isEmpty else { throw PipelineFailure.renderFailed(result.failures.joined(separator: "; ")) }
            byID[plan.id] = result.names.map { directory.appending(path: $0) }
            // An option is named by the words on its own cover, when it has any.
            if let words = resolved.slides.first?.elements.first(where: { $0.kind == .text && $0.textRole == "title" })?.text,
               !words.isEmpty {
                coverWords[plan.id] = words.prefix(1).uppercased() + words.dropFirst().lowercased()
            }
            try store.write(resolved.slides, to: "layouts/\(plan.id)/slides.json")
            var document = CanvasDocument(from: resolved, photos: photoByID)
            document.recipeID = plan.recipeID
            document.stylePackPin = stylePackPin.id
            try store.write(document, to: "documents/\(plan.id).json")
            try store.write(document, to: "documents/originals/\(plan.id).json")
            progress("Rendered option \(optionIndex + 1) of \(plans.count)")
        }
        let attemptedModelAssist = modelAssist && responsesClient != nil
        let styled = looks.compactMap { look -> StoryOption? in
            guard let slides = styleSlides[look.document.id], !slides.isEmpty else { return nil }
            return StoryOption(id: look.document.id, title: look.style.name, slides: slides, stylePackPin: stylePackPin,
                               generationMode: generationMode, runDirectory: runRoot, sourceFolder: folder,
                               modelAssistRequested: attemptedModelAssist, blurb: look.style.blurb, tone: look.style.tone)
        }
        let plain = presentationOrder.filter { byID[$0]?.isEmpty == false && coverWords[$0] == nil }
        let options = styled + presentationOrder.compactMap { id -> StoryOption? in
            guard let slides = byID[id], !slides.isEmpty else { return nil }
            return StoryOption(id: id, title: coverWords[id] ?? "Just photos \((plain.firstIndex(of: id) ?? 0) + 1)",
                               slides: slides, stylePackPin: stylePackPin,
                               generationMode: generationMode, runDirectory: runRoot, sourceFolder: folder,
                               modelAssistRequested: attemptedModelAssist, blurb: "The photos on their own, one after another.")
        }
        guard !options.isEmpty else { throw PipelineFailure.renderFailed(warnings.joined(separator: "; ")) }
        try Task.checkCancellation()
        timings.append(StageTiming(stage: "render", seconds: (clock.now - stageStart).seconds))
        var manifest = RunManifest(runID: runID, createdAt: Date(), sourceFolderLabel: folder.lastPathComponent)
        manifest.photoCount = photos.count
        manifest.exactSet = exactSet
        manifest.keepOrder = keepOrder
        manifest.events = events.map(EventSegmentSummary.init)
        manifest.chosenEvent = chosenEvent
        manifest.storyHint = storyHint
        manifest.aspectRatio = aspect
        manifest.stageTimings = timings
        manifest.warnings = warnings
        manifest.directorStatus = generationMode == .modelDirected ? "ok" : "skipped: photos only"
        manifest.providerCalls = providerCalls
        manifest.totalEstimatedCost = providerCalls.reduce(0) { $0 + $1.estimatedCost }
        manifest.completedAt = Date()
        try store.write(manifest, to: "manifest.json")
        let finalRoot = runsRoot.appending(path: runID, directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: stagingRoot, to: finalRoot)
        let promotedOptions = options.map { option in
            StoryOption(id: option.id, title: option.title, slides: option.slides.map { finalRoot.appending(path: $0.path.replacingOccurrences(of: stagingRoot.path + "/", with: "")) }, stylePackPin: option.stylePackPin, generationMode: option.generationMode, runDirectory: finalRoot, sourceFolder: option.sourceFolder, modelAssistRequested: option.modelAssistRequested, blurb: option.blurb, tone: option.tone)
        }
        completedRun = true
        return promotedOptions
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

    private func thumbnailerURLs(_ candidateIDs: [AssetID], photos: [AssetID: PhotoRecord], folder: URL,
                                 thumbnailer: Thumbnailer, tier: ThumbnailTier, progressName: String,
                                 progress: @escaping @Sendable (String) -> Void) throws -> [AssetID: URL] {
        var result: [AssetID: URL] = [:]
        for (offset, id) in candidateIDs.enumerated() {
            try Task.checkCancellation()
            guard let photo = photos[id] else { continue }
            let source = folder.appending(path: photo.sourceRelativePaths[0])
            result[id] = try? thumbnailer.thumbnail(sha: photo.contentSHA256, source: source, tier: tier)
            progress("\(progressName) · \(offset + 1) of \(candidateIDs.count)")
        }
        return result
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
        case noPhotos, noUsablePhotos, directorProducedNoPlans, renderFailed(String)
        var errorDescription: String? {
            switch self {
            case .noPhotos: "No readable photos were found in the import."
            case .noUsablePhotos: "No photos passed the local quality checks."
            case .directorProducedNoPlans: "The option planner did not return any layouts."
            case .renderFailed(let detail): "Could not render the options. \(detail)"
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
