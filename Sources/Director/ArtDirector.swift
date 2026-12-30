import Core
import Foundation
import ImageIO
import CryptoKit
import Render

public struct CandidateCard: Sendable {
    public let assetID: AssetID
    /// One line of local facts: time, faces, labels, cluster size, flags.
    public let summary: String
    public let capturedAt: Date?
    public let triageJPEG: Data?
    public let planningJPEG: Data?
    /// Local social-safety flags (e.g. very low face-capture quality); treated like triage safety flags.
    public let localFlags: [String]
    public init(assetID: AssetID, summary: String, capturedAt: Date?, triageJPEG: Data?, planningJPEG: Data?,
                localFlags: [String] = []) {
        self.assetID = assetID; self.summary = summary; self.capturedAt = capturedAt
        self.triageJPEG = triageJPEG; self.planningJPEG = planningJPEG; self.localFlags = localFlags
    }
}

public struct DirectorInput: Sendable {
    public var storyLabel: String
    public var dateSpan: String
    /// Calendar days the candidates span, when known; sets how long the story may run.
    public var days: Int?
    public var requestedSlides: Int?
    public var storyHint: String?
    public var allowMultiEventRecap: Bool
    public var exactSet: Bool
    public var keepOrder: Bool
    /// Shortlist in rank order.
    public var shortlist: [CandidateCard]
    /// Given triage scores, returns the planning pool ordered by adjusted rank.
    public var selectPool: @Sendable ([AssetID: TriageScore]) -> [AssetID]
    /// Maximum planner images; exact-set requests use every candidate so the model can inspect
    /// the complete required selection.
    public var maxPlanningImages = 60
    /// Local evidence for the composer engine (triage, flags and sequence intents are filled in by the director).
    public var composition: CompositionContext
    /// Seeds composition and layout, so a run's carousels are reproducible.
    public var runID: String
    public var analysisThumbnails: [AssetID: Data] = [:]
    public var judgeEnabled = false
    public init(storyLabel: String, dateSpan: String, requestedSlides: Int?, shortlist: [CandidateCard],
                selectPool: @escaping @Sendable ([AssetID: TriageScore]) -> [AssetID], composition: CompositionContext,
                runID: String, storyHint: String? = nil, allowMultiEventRecap: Bool = false,
                exactSet: Bool = false, keepOrder: Bool = false) {
        self.storyLabel = storyLabel; self.dateSpan = dateSpan; self.requestedSlides = requestedSlides
        self.shortlist = shortlist; self.selectPool = selectPool; self.composition = composition; self.runID = runID
        self.storyHint = storyHint
        self.allowMultiEventRecap = allowMultiEventRecap
        self.exactSet = exactSet; self.keepOrder = keepOrder
    }
}

public struct Exchange: Sendable {
    public let name: String
    public let request: JSONValue
    public let response: JSONValue?
}

public struct DirectorOutput: Sendable {
    /// ok | partial | fallback | failed: …
    public var status = "failed: not run"
    public var triage: [AssetID: TriageScore] = [:]
    public var pool: [AssetID] = []
    public var spine: SelectionSpine?
    public var recommendedSlideCount: Int?
    /// Baseline first, then the composed directions.
    public var plans: [CarouselPlan] = []
    public var presentationOrder: [String] = []
    public var unavailable: [String: String] = [:]
    public var deviations: [String: Deviation] = [:]
    public var diversity: [ConceptDistance] = []
    public var calls: [ProviderCallRecord] = []
    public var warnings: [String] = []
    public var exchanges: [Exchange] = []
    public var promptVersions: [String: String] = [:]
    public var judgeResults: [JudgeResult] = []
}

public struct ArtDirector: Sendable {
    let client: ResponsesClient
    let stylePack: StylePack
    let log: @Sendable (String) -> Void

    public init(client: ResponsesClient, stylePack: StylePack, log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.client = client; self.stylePack = stylePack; self.log = log
    }

    public func direct(_ input: DirectorInput) async -> DirectorOutput {
        var out = DirectorOutput()
        let cards = Dictionary(uniqueKeysWithValues: input.shortlist.map { ($0.assetID, $0) })

        // 1. Triage
        log("Building the story… triaging \(input.shortlist.count) photos")
        out.triage = await triage(input.shortlist, hint: input.storyHint, label: input.storyLabel, span: input.dateSpan, &out)
        // 2. Planning pool
        out.pool = input.selectPool(out.triage)
        let flagged = Set(out.triage.filter { !$0.value.safety.isEmpty || $0.value.peopleComeOutBadly }.keys)
            .union(input.shortlist.filter { !$0.localFlags.isEmpty }.map(\.assetID))

        // 3. Planning with bounded repair / retry
        log("Art-directing the post… planning from \(out.pool.count) candidates")
        let (response, issues) = await plan(input, pool: out.pool, triage: out.triage, cards: cards, flagged: flagged, &out)

        // 4. Assemble: keep the valid spine and directions, deterministic fallback spine otherwise
        var directions = assemble(response, issues: issues, input: input, cards: cards, flagged: flagged, &out)

        // 4b. A brief the roll can barely support gets a second story: the strongest one the roll
        // holds, planned without the brief and shown as c2 beside it.
        if let strongest = await strongestStory(input, cards: cards, flagged: flagged, &out) {
            directions.insert(strongest, at: min(1, directions.count))
        }

        // 5. Compose every direction (and the baseline) locally: no further model calls.
        if let spine = out.spine {
            var context = input.composition
            context.triage = out.triage
            context.flagged = flagged
            context.sequenceIntent = Dictionary(zip(spine.orderedAssetIDs, spine.sequenceIntent), uniquingKeysWith: { a, _ in a })
            var set = ComposerEngine.composeSet(directions: directions, spine: spine, context: context, runID: input.runID)
            // 5b. The editor's cut: a model looks at each finished option as the owner would and
            // names the photos to cut; the options are composed once more without them.
            if let edited = await editorsCut(set.plans, directions: directions, input: input, cards: cards, &out) {
                directions = edited
                set = ComposerEngine.composeSet(directions: directions, spine: spine, context: context, runID: input.runID)
            }
            out.plans = set.plans
            out.presentationOrder = set.presentationOrder
            out.diversity = set.distances
            out.warnings += set.warnings
            for p in out.plans where !p.isBaseline { out.deviations[p.id] = PlanMetrics.deviation(plan: p, spine: spine) }
            if input.judgeEnabled { await judge(directions: directions, input: input, context: context, out: &out) }
        }
        return out
    }

    /// The editor's cut (2026-12-10). Every failure a blind reviewer found in the finished options
    /// (judge-1: a dark ride split across two slides, a tin roof in fog, the cluttered take of a
    /// portrait, the same arms-wide pose twice, a murky line-up as the closer) is plain to anyone
    /// who looks at the post, and no stage looked at it. One call sees each option's photos in slide
    /// order and names the ones to cut; cuts leave the direction's moments, so the composer can
    /// reach the moment's other frames. Never on an exact set or a kept order.
    static let editFloor = 5

    private func editorsCut(_ plans: [CarouselPlan], directions: [Direction], input: DirectorInput,
                            cards: [AssetID: CandidateCard], _ out: inout DirectorOutput) async -> [Direction]? {
        guard !input.exactSet, !input.keepOrder, !directions.isEmpty, let prompt = load("edit.system", &out) else { return nil }
        let options = plans.filter { !$0.isBaseline && $0.direction != nil }
        guard !options.isEmpty else { return nil }
        var content: [ContentPart] = [.text("\(options.count) options follow. Each photo is introduced by its slide and id.")]
        var shown: Set<AssetID> = []
        for plan in options {
            var order: [(id: AssetID, slide: Int, spans: Bool)] = []
            for (index, slide) in plan.slides.enumerated() {
                for photo in slide.photos {
                    if let at = order.firstIndex(where: { $0.id == photo.assetID }) {
                        if order[at].slide == index { continue }
                        order[at].spans = true
                    } else if photo.role != "reference" {
                        order.append((photo.assetID, index, false))
                    }
                }
            }
            content.append(.text("Option \(plan.id), \(plan.slides.count) slides:"))
            for item in order {
                shown.insert(item.id)
                let card = cards[item.id]
                guard let jpeg = card?.planningJPEG ?? card?.triageJPEG else {
                    content.append(.text("slide \(item.slide + 1): id \(item.id.rawValue) (no image)")); continue
                }
                // A split photo is judged as the viewer swipes it: two slides, each half on its own
                // (a misty scene split into a lone roof and a lone tree, judge-1).
                if item.spans, let (left, right) = Self.halves(jpeg) {
                    content.append(.text("slides \(item.slide + 1) and \(item.slide + 2): id \(item.id.rawValue), one photo split across two slides. Each half below is a slide of its own; if either half has nothing to look at, cut the photo as a misfire."))
                    content.append(.image(jpeg: left, assetID: item.id, detail: "low"))
                    content.append(.image(jpeg: right, assetID: item.id, detail: "low"))
                } else {
                    content.append(.text("slide \(item.slide + 1): id \(item.id.rawValue)"))
                    content.append(.image(jpeg: jpeg, assetID: item.id, detail: "low"))
                }
            }
        }
        let ids = Array(shown).sorted { $0.rawValue < $1.rawValue }
        guard let text = await call("edit", prompt, content, Schemas.edit(options: options.map(\.id), ids: ids),
                                    reasoning: "low", &out, candidates: ids.count),
              let decoded = try? JSONDecoder().decode(EditEnvelope.self, from: Data(text.utf8)) else { return nil }
        var edited = directions
        var changed = false
        for verdict in decoded.options {
            guard let plan = options.first(where: { $0.id == verdict.option }),
                  let index = Int(verdict.option.dropFirst()).map({ $0 - 1 }), edited.indices.contains(index) else { continue }
            let photos = Set(plan.photoAssetIDs)
            var direction = edited[index]
            var touched = false
            // At most a third of what the option shows, never its cover, and the moments keep enough
            // frames to make a post.
            let budget = max(1, photos.count / 3)
            var cuts: [AssetID] = []
            // "Off tone" is taken only for a dark or indoor frame (the neon ride of judge-1): the model
            // also called the coast off tone in a hill trip and cut the owner's whole-trip story down
            // to the hills (eval new-1..3).
            func accepted(_ cut: EditEnvelope.Cut) -> Bool {
                guard cut.reason == "offTone" else { return true }
                let tags = Set(out.triage[cut.photo]?.tags ?? [])
                let dark = (input.composition.features[cut.photo]?.meanLuminance ?? 1) < Look.dimPhotos
                return dark || !tags.isDisjoint(with: ["night", "flash", "venue"])
            }
            for cut in verdict.cuts.filter(accepted).map(\.photo) where photos.contains(cut) && cut != plan.coverAssetID && !cuts.contains(cut) {
                let remaining = direction.moments.flatMap(\.photos).filter { !cuts.contains($0) && $0 != cut }
                guard cuts.count < budget, remaining.count >= Self.editFloor else { break }
                cuts.append(cut)
            }
            if !cuts.isEmpty {
                direction.moments = direction.moments.compactMap { moment in
                    var moment = moment
                    moment.photos.removeAll(where: cuts.contains)
                    moment.mustInclude.removeAll(where: cuts.contains)
                    guard !moment.photos.isEmpty else { return nil }
                    if moment.photos.count < moment.sizeRange.lowerBound { moment.size = moment.photos.count == 1 ? "1" : "few" }
                    return moment
                }
                direction.orderedAssetIDs = direction.moments.isEmpty
                    ? direction.orderedAssetIDs.filter { !cuts.contains($0) } : direction.moments.flatMap(\.photos)
                direction.keepTogether = direction.keepTogether.map { $0.filter { !cuts.contains($0) } }.filter { $0.count >= 2 }
                direction.emphasisAssetIDs.removeAll(where: cuts.contains)
                direction.coverCandidates.removeAll(where: cuts.contains)
                touched = true
            }
            let better = AssetID(rawValue: verdict.betterCover)
            if !verdict.betterCover.isEmpty, photos.contains(better), direction.orderedAssetIDs.contains(better),
               better != plan.coverAssetID {
                direction.coverAssetID = better
                direction.coverCandidates = [better] + direction.coverCandidates.filter { $0 != better }
                touched = true
            }
            if touched {
                changed = true
                let reasons = verdict.cuts.filter { cuts.contains($0.photo) }.map(\.reason)
                out.warnings.append("\(verdict.option): editor cut \(cuts.count) (\(reasons.joined(separator: ", ")))"
                    + (direction.coverAssetID != edited[index].coverAssetID ? ", new cover" : ""))
            }
            edited[index] = direction
        }
        return changed ? edited : nil
    }

    /// The two 4:5 halves of a photo split across two slides: a centred 8:5 crop cut down the middle.
    static func halves(_ jpeg: Data) -> (Data, Data)? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let w = Double(image.width), h = Double(image.height), target = 1.6
        let crop = w / h > target ? CGRect(x: (w - h * target) / 2, y: 0, width: h * target, height: h)
                                  : CGRect(x: 0, y: (h - w / target) / 2, width: w, height: w / target)
        func encode(_ rect: CGRect) -> Data? {
            guard let part = image.cropping(to: rect.integral) else { return nil }
            let data = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(dest, part, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
            return CGImageDestinationFinalize(dest) ? data as Data : nil
        }
        let half = crop.width / 2
        guard let left = encode(CGRect(x: crop.minX, y: crop.minY, width: half, height: crop.height)),
              let right = encode(CGRect(x: crop.minX + half, y: crop.minY, width: half, height: crop.height)) else { return nil }
        return (left, right)
    }

    /// A brief is thin when its photos that look good edge to edge (visual 4+, people not coming
    /// out badly) number fewer than `thinBrief` or a third of those elsewhere in the roll, and
    /// the rest of the roll has at least `strongRoll`.
    /// "The wedding day." had 19 wedding photos, one of them visual 4, in a roll with 38 strong
    /// frames of the misty hills (2026-11-12); counting moments as well called it 14 strong.
    static let thinBrief = 3
    static let strongRoll = 6

    /// The strongest story in the roll, planned without the owner's brief, when the brief is thin.
    private func strongestStory(_ input: DirectorInput, cards: [AssetID: CandidateCard], flagged: Set<AssetID>,
                                _ out: inout DirectorOutput) async -> Direction? {
        guard !input.exactSet, !input.keepOrder else { return nil }
        // Tried and removed (2026-12-10): with no brief, a multi-day roll also got its strongest
        // single story as c2. For one place that meant four frames of one couple in one tea field
        // plus fog (judge-1 P2 "majority rejects", eval new-2 c2).
        guard let brief = input.storyHint,
              out.triage.values.contains(where: { $0.onBrief != nil }) else { return nil }
        func looksGood(_ score: TriageScore) -> Bool { !score.peopleComeOutBadly && (score.visualValue ?? 0) >= 4 }
        let strong = out.triage.values.filter { $0.onBrief == true && looksGood($0) }.count
        let elsewhere = out.triage.values.filter { $0.onBrief == false && looksGood($0) }.count
        // Relative, because the counts swing between runs (1 then 10 wedding frames at visual 4+).
        guard elsewhere >= Self.strongRoll, strong < max(Self.thinBrief, elsewhere / 3) else { return nil }
        // Rank the whole roll as if there were no brief: a frame is as strong as its moment or its look.
        let open = out.triage.mapValues { score -> TriageScore in
            var score = score
            score.emotionalValue = max(score.emotionalValue, score.visualValue ?? 0)
            score.onBrief = nil
            return score
        }
        var unbriefed = input
        unbriefed.storyHint = nil
        let pool = input.selectPool(open)
        log("The brief has \(strong) photos that look good; the rest of the roll has \(elsewhere). Also planning the roll's strongest story")
        let note = "The owner asked for \"\(brief)\", but only \(strong) of its photos look good full screen, against \(elsewhere) elsewhere in the roll. Plan the strongest story this roll can tell instead: one place or stretch of time whose photos share light and mood. It is shown beside the owner's brief as an alternative."
        let (response, issues) = await plan(unbriefed, pool: pool, triage: open, cards: cards, flagged: flagged,
                                            note: note, stage: "strongest", &out)
        let broken = Set(issues.compactMap(\.direction))
        guard let response, var direction = response.directions.enumerated()
            .first(where: { !broken.contains($0.offset) })?.element else {
            out.warnings.append("brief is thin (\(strong) good-looking photos, \(elsewhere) elsewhere); no strongest-story plan was usable")
            return nil
        }
        direction.brief = "Strongest story in the roll (the brief had \(strong) good-looking photos): " + direction.brief
        out.warnings.append("brief is thin (\(strong) good-looking photos, \(elsewhere) elsewhere); c2 is the roll's strongest story")
        return direction
    }

    /// One planner call with bounded repair and retry.
    private func plan(_ input: DirectorInput, pool: [AssetID], triage: [AssetID: TriageScore],
                      cards: [AssetID: CandidateCard], flagged: Set<AssetID>, note: String? = nil,
                      stage: String = "planner", _ out: inout DirectorOutput) async -> (PlannerResponse?, [ValidationIssue]) {
        var response: PlannerResponse?
        var issues: [ValidationIssue] = []
        var content = plannerContent(input, pool: pool, cards: cards, triage: triage)
        if let note { content.insert(.text(note), at: 0) }
        let schema = Schemas.planner(ids: pool)
        guard let prompt = load("planner.system", &out) else { return (nil, []) }
        let requested = input.requestedSlides
        func consider(_ text: String) {
            let (r, i) = decode(text, pool: pool, flagged: flagged, requested: requested, exactSet: input.exactSet, keepOrder: input.keepOrder)
            if let r, response.map({ Self.quality(r, i) > Self.quality($0, issues) }) ?? true { (response, issues) = (r, i) }
        }
        let first = await call(stage, prompt, content, schema, reasoning: PlannerExperiment.reasoning, &out)
        if let first {
            consider(first)
            if response == nil { issues = decode(first, pool: pool, flagged: flagged, requested: requested, exactSet: input.exactSet, keepOrder: input.keepOrder).1 }
            if !issues.isEmpty, let repair = load("repair.system", &out) {
                let repairContent: [ContentPart] = [
                    .text("Candidate ids: \(pool.map(\.rawValue).joined(separator: ", "))"),
                    .text("Validation errors:\n" + issues.map { "- \($0)" }.joined(separator: "\n")),
                    .text("Original JSON:\n" + first),
                ]
                if let fixed = await call("repair", repair, repairContent, schema, reasoning: "low", &out) { consider(fixed) }
            }
        }
        if response == nil || !issues.isEmpty {
            var retryContent = content
            if !issues.isEmpty {
                retryContent.append(.text("Your previous attempt was invalid: " + issues.prefix(12).map(\.description).joined(separator: "; ")))
            }
            if let retry = await call("retry", prompt, retryContent, schema, reasoning: PlannerExperiment.reasoning, &out) { consider(retry) }
        }
        if !issues.isEmpty { out.warnings.append("\(stage) issues after repair/retry: " + issues.prefix(8).map(\.description).joined(separator: "; ")) }
        // Directions that repeat each other get one repair; the result is taken only when it is
        // valid and repeats less, so an overlap never costs a direction.
        if let current = response, issues.isEmpty,
           case let soft = PlanValidator.overlaps(current, pool: pool, exactSet: input.exactSet, keepOrder: input.keepOrder), !soft.isEmpty,
           let repair = load("repair.system", &out),
           let original = String(data: (try? JSONEncoder().encode(current)) ?? Data(), encoding: .utf8) {
            let repairContent: [ContentPart] = [
                .text("Candidate ids: \(pool.map(\.rawValue).joined(separator: ", "))"),
                .text("Validation errors:\n" + soft.map { "- \($0)" }.joined(separator: "\n")),
                .text("Original JSON:\n" + original),
            ]
            if let fixed = await call("repair", repair, repairContent, schema, reasoning: "low", &out) {
                let (r, i) = decode(fixed, pool: pool, flagged: flagged, requested: requested, exactSet: input.exactSet, keepOrder: input.keepOrder)
                if let r, i.isEmpty,
                   PlanValidator.overlaps(r, pool: pool, exactSet: input.exactSet, keepOrder: input.keepOrder).count < soft.count {
                    response = r
                } else {
                    out.warnings.append("\(stage): directions still share most of their photos after repair")
                }
            }
        }
        return (response, issues)
    }

    private func judge(directions: [Direction], input: DirectorInput, context: CompositionContext, out: inout DirectorOutput) async {
        guard let prompt = load("judge.system", &out) else { return }
        let count = min(6, max(2, stylePack.judge?.candidates ?? 6))
        for (index, direction) in directions.enumerated() {
            let id = "c\(index + 1)"
            guard let composed = out.plans.first(where: { $0.id == id }), let finalDirection = composed.direction,
                  let compositionSeed = composed.compositionSeed, let seed = UInt64(compositionSeed, radix: 16) else { continue }
            if composed.slides.contains(where: { $0.placement != nil }) {
                out.judgeResults.append(JudgeResult(directionID: id, candidateFingerprints: [], model: client.model,
                    promptVersion: prompt.version, skipped: "page search selected an authored composition"))
                continue
            }
            let finalLayoutSeed = ComposerEngine.layoutSeed(runID: input.runID, id: id)
            let candidates = ComposerEngine.candidates(finalDirection, id: id, context: context, seed: seed,
                                                       layoutSeed: finalLayoutSeed, limit: count)
            guard candidates.count >= 2 else {
                out.judgeResults.append(JudgeResult(directionID: id, candidateFingerprints: candidates.map { Self.fingerprint($0.plan) }, model: client.model, promptVersion: prompt.version, skipped: "fewer than two safe candidates")); continue
            }
            let labels = (0..<candidates.count).map { String(UnicodeScalar(65 + $0)!) }
            do {
                let sourceFolder = FileManager.default.temporaryDirectory.appending(path: "ak14-judge-\(UUID().uuidString)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: sourceFolder, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: sourceFolder) }
                var thumbnailRecords = context.photos
                for (asset, original) in context.photos {
                    guard let data = input.analysisThumbnails[asset], let path = original.sourceRelativePaths.first else { continue }
                    let target = sourceFolder.appending(path: path)
                    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: target)
                    if let image = CGImageSourceCreateWithData(data as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) {
                        thumbnailRecords[asset] = PhotoRecord(assetID: original.assetID, contentSHA256: original.contentSHA256, sourceRelativePaths: original.sourceRelativePaths, byteCount: data.count, fileType: "public.jpeg", pixelWidth: image.width, pixelHeight: image.height, exifOrientation: 1, metadata: original.metadata)
                    }
                }
                let stripData = try candidates.map { candidate -> Data in
                    let resolved = LayoutResolver.resolve(candidate.plan, context: LayoutContext(aspect: context.aspect, photos: context.photos,
                        features: context.features, stylePack: context.stylePack,
                        seed: ComposerEngine.layoutSeed(runID: input.runID, id: id), storyHint: context.storyHint,
                        vocabulary: candidate.plan.isBaseline ? [] : context.vocabulary,
                        pages: candidate.plan.isBaseline ? [] : context.pages, keepOrder: context.keepOrder))
                    return try StripRenderer().strip(resolved, photos: thumbnailRecords, sourceFolder: sourceFolder)
                }
                let stripURLs = try stripData.enumerated().map { index, bytes -> URL in
                    let url = FileManager.default.temporaryDirectory.appending(path: "ak14-judge-strip-\(UUID().uuidString).jpg")
                    try bytes.write(to: url); return url
                }
                defer { stripURLs.forEach { try? FileManager.default.removeItem(at: $0) } }
                var totalCost = 0.0, totalLatency = 0.0
                var rankings: [[String]] = [], reasons: [String] = []
                for order in [Array(candidates.indices), Array(candidates.indices.reversed())] {
                    let orderedLabels = order.map { labels[$0] }
                    var content: [ContentPart] = [.text("Constitution:\n\(stylePack.constitution ?? "")\nTrend notes: \(stylePack.trendNotes?.joined(separator: " ") ?? "")\nOwner story: \(input.storyHint ?? "")\nDirection brief: \(direction.brief)\nRank these strips, labelled in this order: \(orderedLabels.joined(separator: ", ")).")]
                    for i in order {
                        let bytes = try Data(contentsOf: stripURLs[i])
                        content.append(.text("Candidate \(labels[i])"))
                        content.append(.image(jpeg: bytes, assetID: candidates[i].plan.coverAssetID ?? direction.coverAssetID, detail: "low"))
                    }
                    let result = try await client.call(system: prompt.text, content: content, schemaName: "judge",
                                                        schema: Schemas.judge(labels: labels), reasoning: "low",
                                                        maxOutputTokens: 4_000)
                    totalCost += Pricing.estimate(result.usage); totalLatency += result.latencySeconds
                    var record = ProviderCallRecord(stage: "judge", model: client.model, promptVersion: prompt.version)
                    record.inputTokens = result.usage.input; record.cachedTokens = result.usage.cached; record.outputTokens = result.usage.output
                    record.reasoningTokens = result.usage.reasoning; record.imageCount = result.imageCount; record.thumbnailBytes = result.imageBytes
                    record.latencySeconds = result.latencySeconds; record.retryCount = result.retryCount; record.estimatedCost = Pricing.estimate(result.usage)
                    record.ok = true; record.responseID = result.responseID; out.calls.append(record)
                    out.exchanges.append(Exchange(name: "\(out.exchanges.count + 1)-judge", request: result.redactedRequest, response: result.rawResponse))
                    let decoded = try JSONDecoder().decode(JudgeEnvelope.self, from: Data(result.outputText.utf8))
                    guard decoded.ranking.count == candidates.count, Set(decoded.ranking) == Set(labels),
                          !decoded.reasons.isEmpty, decoded.reasons.allSatisfy(Schemas.judgeReasons.contains) else { throw JudgeError.invalid }
                    rankings.append(decoded.ranking); reasons += decoded.reasons
                }
                var points = Dictionary(uniqueKeysWithValues: labels.map { ($0, 0) })
                for ranking in rankings { for (rank, label) in ranking.enumerated() { points[label, default: 0] += candidates.count - rank } }
                guard let winner = labels.sorted(by: { points[$0, default: 0] == points[$1, default: 0] ? $0 < $1 : points[$0, default: 0] > points[$1, default: 0] }).first,
                      let winningIndex = labels.firstIndex(of: winner) else { throw JudgeError.invalid }
                if let planIndex = out.plans.firstIndex(where: { $0.id == id }) { out.plans[planIndex] = candidates[winningIndex].plan }
                out.judgeResults.append(JudgeResult(directionID: id, candidateFingerprints: candidates.map { Self.fingerprint($0.plan) }, stripSHA256: stripData.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }, winnerIndex: winningIndex, ranking: rankings[0].compactMap { labels.firstIndex(of: $0) }, orderRankings: rankings.map { $0.compactMap { labels.firstIndex(of: $0) } }, reasons: Array(Set(reasons)).sorted(), model: client.model, promptVersion: prompt.version, costUSD: totalCost, latency: totalLatency))
            } catch {
                out.judgeResults.append(JudgeResult(directionID: id, candidateFingerprints: candidates.map { Self.fingerprint($0.plan) }, model: client.model, promptVersion: prompt.version, skipped: "\(error)"))
            }
        }
    }

    private static func fingerprint(_ plan: CarouselPlan) -> String {
        let data = (try? JSONCoding.encoder.encode(plan.slides)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Steps

    /// Says how good each photo is, and nothing more: which to use and how to lay them out is decided on the device.
    public static func score(_ cards: [CandidateCard], client: ResponsesClient, label: String, dateSpan: String, brief: String?) async -> DirectorOutput {
        var out = DirectorOutput()
        guard let pack = try? StylePackLoader.load() else { return out }
        out.triage = await ArtDirector(client: client, stylePack: pack).triage(cards, hint: brief, label: label, span: dateSpan, &out)
        out.status = out.triage.isEmpty ? "failed: no scores" : "ok"
        return out
    }

    private func triage(_ shortlist: [CandidateCard], hint: String?, label: String, span: String, _ out: inout DirectorOutput) async -> [AssetID: TriageScore] {
        guard let prompt = load("triage.system", &out) else { return [:] }
        var result: [AssetID: TriageScore] = [:]
        var pending = shortlist.filter { $0.triageJPEG != nil }
        // One call holds at most this many photos, so a long list is answered in full. Triage v7's
        // two extra fields ran 100-photo replies past 5,000 tokens (2026-11-12).
        let batchSize = 60
        for attempt in 0..<2 where !pending.isEmpty {
          let waiting = pending
          for start in stride(from: 0, to: waiting.count, by: batchSize) {
            let pending = Array(waiting[start..<min(start + batchSize, waiting.count)])
            var content: [ContentPart] = []
            if let hint { content.append(.text("The owner describes this post as: \"\(hint)\". Treat it as the primary brief: what the post is about, who and what matters, and anything they want left out.")) }
            content.append(.text("Event: \(label) (\(span)). \(pending.count) candidate photos follow."))
            for c in pending {
                content.append(.text("id \(c.assetID.rawValue): \(c.summary)"))
                content.append(.image(jpeg: c.triageJPEG!, assetID: c.assetID, detail: "low"))
            }
            let stage = attempt == 0 ? "triage" : "triage-repair"
            guard let text = await call(stage, prompt, content, Schemas.triage(ids: pending.map(\.assetID)),
                                        reasoning: "low", &out, candidates: pending.count) else { continue }
            guard let items = try? JSONDecoder().decode(TriageEnvelope.self, from: Data(text.utf8)).results else {
                out.warnings.append("triage output could not be decoded"); continue
            }
            for item in items where pending.contains(where: { $0.assetID == item.id }) {
                result[item.id] = TriageScore(emotionalValue: item.emotionalValue, imperfection: item.imperfection,
                                              safety: item.safety, tags: item.tags, confidence: item.confidence,
                                              people: item.people, visualValue: item.visualValue,
                                              onBrief: hint == nil ? nil : item.onBrief)
            }
          }
          pending = pending.filter { result[$0.assetID] == nil }
        }
        if !pending.isEmpty { out.warnings.append("triage missing for \(pending.count) photos; local ranking used for them") }
        return result
    }

    /// How long the story should run when the owner gave no slide count. A trip of several days
    /// is told across its days and places; one afternoon stays short. The owner said yes to a trip of
    /// 9-10 photos over 13-14 slides (r21t); 10-15 photos gave 17 slides (runs-i2 c1, 2026-12-10).
    static func lengthAdvice(days: Int?) -> String {
        switch days ?? 1 {
        case ...1: return "Choose the length yourself: usually 6-10 photos, fewer if the pool is weak."
        case 2: return "These photos span 2 days. Choose the length yourself: usually 8-12 photos, covering both days."
        default: return "These photos span \(days!) days. Tell the whole stretch, not one afternoon of it: usually 9-12 photos across its days and places, never more than 14. Each place gets its best frame or two, not every good one. Never pad with weak or repeated frames."
        }
    }

    private func plannerContent(_ input: DirectorInput, pool: [AssetID], cards: [AssetID: CandidateCard],
                                triage: [AssetID: TriageScore]) -> [ContentPart] {
        let target = input.exactSet ? "The requested slide count is handled by grouping during composition; keep every candidate in the spine."
            : input.requestedSlides.map { "The owner wants about \($0) slides. Treat that as a soft page-count target: choose photos for the story, and let the layout engine decide how many photos share each slide. List moments with ranked alternatives." }
                ?? Self.lengthAdvice(days: input.days)
        let constitution = stylePack.constitution ?? Self.defaultConstitution
        var content: [ContentPart] = [.text("""
        Event: \(input.storyLabel) (\(input.dateSpan)). \(pool.count) candidates, listed best-first by a local ranking (which is only a hint).
        \(target)
        Taste constitution:\n\(constitution)
        \(stylePack.trendNotes.map { "Trend notes:\n" + $0.map { "- " + $0 }.joined(separator: "\n") } ?? "")
        Available decorationIDs: \(stylePack.decorationIDs.joined(separator: ", ")).
        Style hints: \(stylePack.promptHints.joined(separator: " "))
        """)]
        if input.exactSet {
            content.insert(.text("The owner selected this exact set: use every candidate exactly once in the spine and every direction. Decide their order, cover and directions." + (input.keepOrder ? " Preserve the listed input order in the spine and every direction; choose only the cover and styles." : "")), at: 0)
        }
        if input.allowMultiEventRecap {
            content.insert(.text("The owner explicitly chose one story across all detected occasions. A multi-event recap is allowed; keep transitions honest and include only photos that support that recap."), at: 0)
        }
        if let hint = input.storyHint {
            content.insert(.text("The owner describes this post as: \"\(hint)\". Treat it as the primary brief: what the post is about, who and what matters, and anything they want left out."), at: 0)
        }
        let imageIDs = input.exactSet ? Set(pool) : Set(pool.prefix(min(input.maxPlanningImages, PlannerExperiment.maxImages)))
        for id in pool {
            guard let card = cards[id] else { continue }
            var line = "id \(id.rawValue): \(card.summary)"
            if let t = triage[id] {
                line += " | emotional \(t.emotionalValue)/5"
                if let visual = t.visualValue { line += ", visual \(visual)/5" }
                if t.onBrief == false { line += ", off-brief" }
                line += ", imperfection \(t.imperfection)"
                if !t.tags.isEmpty { line += ", tags \(t.tags.joined(separator: " "))" }
                if let people = t.people, people != "none" { line += ", people \(people)" }
                if !t.safety.isEmpty { line += ", SAFETY \(t.safety.joined(separator: " "))" }
            }
            if !card.localFlags.isEmpty { line += " | SAFETY \(card.localFlags.joined(separator: " ")) (never use as a cover)" }
            if !PageSearch.fillsEdge(id, context: input.composition) {
                line += " | SHOWS SMALL: too wide to fill a slide or cross one without cutting a person"
            }
            content.append(.text(line))
            if imageIDs.contains(id), let jpeg = card.planningJPEG {
                content.append(.image(jpeg: jpeg, assetID: id, detail: PlannerExperiment.detail))
            }
        }
        return content
    }

    private static let defaultConstitution = """
- Good composition requires hierarchy.
- Not every photo needs decoration.
- Not every slide should have the same density.
- Imperfection can carry emotional value; repeated perfection feels artificial.
- A carousel should respond to its particular photos.
- Surprise is valuable when coherent.
- Do not optimize every image for generic beauty.
- Random images (signs, food, details) can provide rhythm and personality.
- Whitespace is an active compositional element.
- A cover should create interest, not merely maximize aesthetic score.
- Different directions must differ structurally.
- A plain photo can outperform a designed slide. Design must earn its presence.
"""

    /// Spine validity dominates, then the number of valid directions, then fewer issues.
    static func quality(_ response: PlannerResponse, _ issues: [ValidationIssue]) -> (Int, Int, Int) {
        let spineOK = !issues.contains { $0.direction == nil && $0.path.hasPrefix("spine") && $0.path != "spine.cover" }
        let broken = Set(issues.compactMap(\.direction))
        return (spineOK ? 1 : 0, response.directions.indices.filter { !broken.contains($0) }.count, -issues.count)
    }

    /// Moves the first unflagged photo to the front so a flagged face is never the cover.
    static func safeCover(_ spine: SelectionSpine, flagged: Set<AssetID>) -> SelectionSpine {
        guard let cover = spine.coverAssetID, flagged.contains(cover),
              let i = spine.orderedAssetIDs.firstIndex(where: { !flagged.contains($0) }) else { return spine }
        var s = spine
        s.orderedAssetIDs.insert(s.orderedAssetIDs.remove(at: i), at: 0)
        return s
    }

    /// Sets the spine (the model's, or a deterministic fallback) and returns the directions that passed validation.
    private func assemble(_ response: PlannerResponse?, issues: [ValidationIssue], input: DirectorInput,
                          cards: [AssetID: CandidateCard], flagged: Set<AssetID>, _ out: inout DirectorOutput) -> [Direction] {
        // A flagged cover alone is fixable locally; any other spine issue means the model's story is unusable.
        let spineOK = response != nil && !issues.contains { $0.direction == nil && $0.path.hasPrefix("spine") && $0.path != "spine.cover" }
        var spine: SelectionSpine
        if spineOK, let response {
            spine = response.spine
            if input.keepOrder { spine.orderedAssetIDs = out.pool; spine.sequenceIntent = out.pool.map { _ in response.spine.sequenceIntent.first ?? .build } }
        } else {
            // The composer groups these photos into pages. A six-page target must not
            // discard otherwise useful fallback candidates before it gets that chance.
            let modern = response?.directions.contains { !$0.moments.isEmpty } == true
            let fallbackCount = modern ? max(10, input.requestedSlides ?? 10) : (input.requestedSlides ?? 10)
            let n = input.exactSet ? out.pool.count : min(fallbackCount, out.pool.count)
            let ids = input.exactSet && input.keepOrder ? Array(out.pool.prefix(n)) : Array(out.pool.prefix(n)).sorted {
                (cards[$0]?.capturedAt ?? .distantFuture, $0) < (cards[$1]?.capturedAt ?? .distantFuture, $1)
            }
            spine = SelectionSpine(orderedAssetIDs: ids, sequenceIntent: ids.map { _ in .build }, rationale: [])
            out.warnings.append("used deterministic fallback spine (top-ranked photos in time order)")
        }
        if !input.keepOrder { spine = Self.safeCover(spine, flagged: flagged) }
        out.spine = spine
        out.recommendedSlideCount = spine.orderedAssetIDs.count

        guard spineOK, let response else {
            out.unavailable["directions"] = response == nil ? "planner produced no usable response" : "the model's selection spine was invalid"
            out.status = "fallback"
            return []
        }
        let broken = Set(issues.compactMap(\.direction))
        let valid = response.directions.enumerated().filter { !broken.contains($0.offset) }.map(\.element)
        if !broken.isEmpty { out.unavailable["directions"] = "\(broken.count) of \(response.directions.count) invalid after repair/retry" }
        out.status = valid.isEmpty ? "fallback" : broken.isEmpty ? "ok" : "partial"
        return valid
    }

    // MARK: - Helpers

    private func load(_ name: String, _ out: inout DirectorOutput) -> Prompt? {
        do {
            let p = try Prompts.load(name)
            out.promptVersions[name] = p.version
            return p
        } catch {
            out.warnings.append("missing prompt \(name)")
            return nil
        }
    }

    private func call(_ stage: String, _ prompt: Prompt, _ content: [ContentPart], _ schema: JSONValue,
                      reasoning: String, _ out: inout DirectorOutput, candidates: Int = 0) async -> String? {
        var record = ProviderCallRecord(stage: stage, model: client.model, promptVersion: prompt.version)
        record.candidateCount = candidates
        do {
            let r = try await client.call(system: prompt.text, content: content, schemaName: stage.replacingOccurrences(of: "-", with: "_"),
                                          schema: schema, reasoning: reasoning,
                                          maxOutputTokens: Self.maxOutputTokens(for: stage))
            record.inputTokens = r.usage.input; record.cachedTokens = r.usage.cached
            record.outputTokens = r.usage.output; record.reasoningTokens = r.usage.reasoning
            record.imageCount = r.imageCount; record.thumbnailBytes = r.imageBytes
            record.latencySeconds = r.latencySeconds; record.retryCount = r.retryCount
            record.estimatedCost = Pricing.estimate(r.usage); record.ok = true; record.responseID = r.responseID
            out.calls.append(record)
            out.exchanges.append(Exchange(name: "\(out.exchanges.count + 1)-\(stage)", request: r.redactedRequest, response: r.rawResponse))
            return r.outputText
        } catch let f as CallFailure {
            record.inputTokens = f.usage.input; record.cachedTokens = f.usage.cached
            record.outputTokens = f.usage.output; record.reasoningTokens = f.usage.reasoning
            record.imageCount = f.imageCount; record.thumbnailBytes = f.imageBytes
            record.latencySeconds = f.latencySeconds; record.retryCount = f.retryCount
            record.estimatedCost = Pricing.estimate(f.usage); record.error = f.description
            out.calls.append(record)
            out.exchanges.append(Exchange(name: "\(out.exchanges.count + 1)-\(stage)", request: f.redactedRequest, response: f.rawResponse))
            out.warnings.append("\(stage) call failed: \(f)")
            return nil
        } catch {
            record.error = "\(error)"
            out.calls.append(record)
            out.warnings.append("\(stage) call failed: \(error)")
            return nil
        }
    }

    /// Leaves ample headroom above the largest observed completed response while preventing
    /// an accidental default of 16k tokens from extending a constrained JSON call.
    private static func maxOutputTokens(for stage: String) -> Int {
        switch stage {
        case "triage", "triage-repair": return 8_000
        case "repair": return 5_000
        // Reasoning tokens count against the cap: high reasoning ran out at 8,000 (runs-i3h).
        case "planner", "strongest", "retry": return PlannerExperiment.reasoning == "low" ? 8_000 : 32_000
        default: return 8_000
        }
    }

    private func decode(_ text: String, pool: [AssetID], flagged: Set<AssetID>, requested: Int?, exactSet: Bool, keepOrder: Bool) -> (PlannerResponse?, [ValidationIssue]) {
        do {
            var r = try JSONDecoder().decode(PlannerResponse.self, from: Data(text.utf8))
            r.recommendedSlideCount = r.spine.orderedAssetIDs.count
            // Sequence intents are a soft layout hint. A short or long list is padded or trimmed
            // rather than throwing the whole story away: the model sent 3 for 5 photos three times
            // in a row on "The wedding day." (2026-11-12) and the run fell back to a local spine.
            let wanted = r.spine.orderedAssetIDs.count
            if r.spine.sequenceIntent.count != wanted {
                r.spine.sequenceIntent = (0..<wanted).map { i in
                    i < r.spine.sequenceIntent.count ? r.spine.sequenceIntent[i] : (i == 0 ? .opener : i == wanted - 1 ? .closer : .build)
                }
            }
            if keepOrder {
                r.spine.orderedAssetIDs = pool
                r.spine.sequenceIntent = pool.map { _ in r.spine.sequenceIntent.first ?? .build }
                r.directions = r.directions.map { direction in
                    guard direction.moments.isEmpty else { return direction }
                    var legacy = direction
                    legacy.orderedAssetIDs = pool
                    return legacy
                }
            }
            return (r, PlanValidator.validate(r, pool: pool, flagged: flagged, requestedSlides: requested, exactSet: exactSet, keepOrder: keepOrder))
        } catch {
            return (nil, [ValidationIssue(path: "json", message: "could not decode: \(error)")])
        }
    }
}

private struct TriageEnvelope: Decodable {
    struct Item: Decodable {
        let id: AssetID
        let emotionalValue: Int
        let imperfection: String
        let safety: [String]
        let tags: [String]
        let confidence: String
        let people: String?
        let visualValue: Int?
        let onBrief: Bool?
    }
    let results: [Item]
}

private struct JudgeEnvelope: Decodable { let ranking: [String]; let reasons: [String] }
struct EditEnvelope: Decodable {
    struct Cut: Decodable { let photo: AssetID; let reason: String; let sameAs: String }
    struct Option: Decodable { let option: String; let cuts: [Cut]; let betterCover: String }
    let options: [Option]
}
private enum JudgeError: Error { case invalid }

/// Latency experiment overrides (docs/reviews/2026-09-27-director-latency.md). Read from the environment on the
/// Mac CLI only; unset means production behaviour (low reasoning, high-detail images, the input's image cap).
enum PlannerExperiment {
    static var reasoning: String { value("AK14_PLANNER_REASONING", allowed: ["low", "medium", "high"]) ?? "low" }
    static var detail: String { value("AK14_PLANNER_DETAIL", allowed: ["low", "high", "auto"]) ?? "high" }
    static var maxImages: Int { ProcessInfo.processInfo.environment["AK14_PLANNER_MAX_IMAGES"].flatMap(Int.init) ?? .max }
    private static func value(_ key: String, allowed: Set<String>) -> String? {
        ProcessInfo.processInfo.environment[key].flatMap { allowed.contains($0) ? $0 : nil }
    }
}
