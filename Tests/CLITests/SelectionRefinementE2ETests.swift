import Foundation
import Testing
import Render
import TestSupport
@testable import Core
@testable import Director

@Test func burstTriageSurfacesBalancedExpressiveAlternate() throws {
    let ids = [AssetID(rawValue: "burst-representative"), AssetID(rawValue: "burst-technical"),
               AssetID(rawValue: "burst-expressive")]
    let photos = ids.enumerated().map { index, id in
        PhotoRecord(assetID: id, contentSHA256: "fixture-\(index)", sourceRelativePaths: ["\(id).jpg"],
                    byteCount: 100, fileType: "public.jpeg", pixelWidth: 1200, pixelHeight: 1600,
                    exifOrientation: 1, metadata: CaptureMetadata())
    }
    var representative = PhotoFeatures(assetID: ids[0], analyzerVersion: "fixture")
    representative.sharpness = 0.12
    representative.aestheticScore = 0.5
    representative.faces = [FaceRegion(box: UnitRect(x: 0.2, y: 0.2, width: 0.25, height: 0.3), captureQuality: 0.7)]
    var technical = PhotoFeatures(assetID: ids[1], analyzerVersion: "fixture")
    technical.sharpness = 0.15
    technical.aestheticScore = 0.1
    var expressive = PhotoFeatures(assetID: ids[2], analyzerVersion: "fixture")
    expressive.sharpness = 0.06
    expressive.aestheticScore = 0.3
    expressive.salientRegions = [UnitRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)]
    expressive.faces = [FaceRegion(box: UnitRect(x: 0.2, y: 0.2, width: 0.25, height: 0.3), captureQuality: 0.6)]
    let features = [ids[0]: representative, ids[1]: technical, ids[2]: expressive]
    let cluster = ShotCluster(clusterID: "burst", memberAssetIDs: ids, representativeAssetID: ids[0],
                              kind: .nearDuplicate, maxDistance: 0.05, captureSpanSeconds: 2)
    let selected = RankedCandidate(assetID: ids[0], clusterID: "burst", clusterSize: 3,
                                   components: RankComponents(penalty: 0, base: 0.7), score: 0.7,
                                   selectionReason: "rank")
    let junk = ids.map { JunkDisposition(assetID: $0, verdict: .keep, reasons: []) }
    let result = ReductionResult(config: ReductionConfig(), clusters: [cluster], junk: junk,
                                 ranked: [selected], shortlist: [selected], funnel: Funnel())

    #expect(result.config.technicalScore(features[ids[1]]) > result.config.technicalScore(features[ids[2]]))
    let previousWinner = ids.dropFirst().max { lhs, rhs in
        result.config.technicalScore(features[lhs]) < result.config.technicalScore(features[rhs])
    }
    #expect(previousWinner == ids[1])

    let candidates = result.triageCandidates(photos: photos, features: features)
    #expect(candidates.map(\.assetID) == [ids[0], ids[2]])
    let oldSingleAlternate = CandidateRanker.rank(photos: photos, features: features,
                                                  clusters: [{ var c = cluster; c.representativeAssetID = ids[1]; return c }()],
                                                  junk: Dictionary(uniqueKeysWithValues: junk.map { ($0.assetID, $0) }),
                                                  config: result.config).first
    #expect((oldSingleAlternate?.score ?? 0) < (candidates.last?.score ?? 0))
}

@Test func modernMomentPlanMayExceedSoftSlideTargetButLegacySingleMayNot() {
    let ids = (0..<9).map { AssetID(rawValue: "photo-\($0)") }
    let spine = SelectionSpine(orderedAssetIDs: ids, sequenceIntent: ids.map { _ in .build }, rationale: [])
    let moment = Direction.Moment(label: "the day", photos: ids, mustInclude: [], size: "many")
    let direction = Direction(brief: "The day", style: .baseline, coverAssetID: ids[0], orderedAssetIDs: ids,
                             moments: [moment], coverCandidates: [ids[0]])
    let modern = PlannerResponse(recommendedSlideCount: 6, spine: spine, directions: [direction])
    let issues = PlanValidator.validate(modern, pool: ids, flagged: [], requestedSlides: 6)
    #expect(issues.isEmpty, "\(issues)")

    var legacy = direction
    legacy.moments = []
    legacy.style.grouping = "single"
    let legacyIssues = PlanValidator.validate(PlannerResponse(recommendedSlideCount: 9, spine: spine, directions: [legacy]),
                                              pool: ids, flagged: [], requestedSlides: 6)
    #expect(legacyIssues.contains { $0.path == "directions[0].orderedAssetIDs" })
}

private final class CapturingResponsesTransport: ResponsesTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let base = FakeModel(withMoments: true)
    private var captured: Data?
    private let invalidSpine: Bool

    init(invalidSpine: Bool = false) { self.invalidSpine = invalidSpine }

    var request: JSONValue? {
        lock.withLock { captured.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) } }
    }

    func send(_ body: Data) async throws -> (status: Int, body: Data) {
        lock.withLock { captured = body }
        let response = try await base.send(body)
        // This test needs a valid exact-set response. The general FakeModel appends
        // extra candidate IDs to some directions, which duplicates IDs in exact mode.
        let request = try JSONDecoder().decode(JSONValue.self, from: body)
        let schema = try #require(request["text"]?["format"]?["schema"])
        let text = FakeModel.planner(schema, duplicate: false, useAll: true, keepOrder: true, withMoments: true)
        var plan = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        if invalidSpine {
            var spine = try #require(plan["spine"] as? [String: Any])
            spine["orderedAssetIDs"] = ["unknown-photo"]
            plan["spine"] = spine
        }
        let responseText = String(decoding: try JSONSerialization.data(withJSONObject: plan), as: UTF8.self)
        var envelope = try #require(JSONSerialization.jsonObject(with: response.body) as? [String: Any])
        envelope["output"] = [["type": "message", "content": [["type": "output_text", "text": responseText]]]]
        return (response.status, try JSONSerialization.data(withJSONObject: envelope))
    }
}

@Test func modernFallbackDoesNotReduceALargeRequestedPostToTenPhotos() async throws {
    let ids = (0..<16).map { AssetID(rawValue: "fallback-\($0)") }
    let pack = try StylePackLoader.load()
    let cards = ids.map { CandidateCard(assetID: $0, summary: "a moment", capturedAt: nil,
                                        triageJPEG: nil, planningJPEG: nil) }
    let context = CompositionContext(aspect: .portrait4x5, photos: [:], features: [:], triage: [:],
                                     flagged: [], sequenceIntent: [:], stylePack: pack, maxSlides: 15)
    let transport = CapturingResponsesTransport(invalidSpine: true)
    let director = ArtDirector(client: ResponsesClient(transport: transport, sleep: { _ in }), stylePack: pack)
    let input = DirectorInput(storyLabel: "a day", dateSpan: "one day", requestedSlides: 15,
                              shortlist: cards, selectPool: { _ in ids }, composition: context, runID: "fallback-fifteen")
    let output = await director.direct(input)
    #expect(output.status == "fallback")
    #expect(output.spine?.orderedAssetIDs.count == 15)
    let selected = Set(output.spine?.orderedAssetIDs ?? [])
    #expect(selected.isSubset(of: Set(ids)))
}

@Test func exactSetPlanningAttachesVisualEvidenceForEveryRequiredCandidate() async throws {
    var pack = try StylePackLoader.load()
    pack.constitution = nil
    let ids = (0..<12).map { AssetID(rawValue: "pool-\($0)") }
    let photos = ids.map { id in
        PhotoRecord(assetID: id, contentSHA256: id.rawValue, sourceRelativePaths: [], byteCount: 1,
                    fileType: "public.jpeg", pixelWidth: 1200, pixelHeight: 1600, exifOrientation: 1,
                    metadata: CaptureMetadata())
    }
    let context = CompositionContext(aspect: .portrait4x5,
                                     photos: Dictionary(uniqueKeysWithValues: photos.map { ($0.assetID, $0) }),
                                     features: [:], triage: [:], flagged: [], sequenceIntent: [:],
                                     stylePack: pack, maxSlides: 6)
    let cards = ids.enumerated().map { index, id in
        CandidateCard(assetID: id, summary: "Story frame \(index)", capturedAt: nil,
                      triageJPEG: nil, planningJPEG: Data([0xFF, UInt8(index)]))
    }
    let transport = CapturingResponsesTransport()
    let director = ArtDirector(client: ResponsesClient(transport: transport, sleep: { _ in }), stylePack: pack)
    var input = DirectorInput(storyLabel: "a personal event", dateSpan: "a single day", requestedSlides: 6,
                              shortlist: cards, selectPool: { _ in ids }, composition: context, runID: "selection-refinement")
    input.exactSet = true
    input.maxPlanningImages = 4
    let output = await director.direct(input)
    #expect(output.status == "ok", "\(output.warnings.joined(separator: "; "))")
    #expect(output.spine?.orderedAssetIDs.count == ids.count)
    let request = try #require(transport.request)
    let parts = request["input"]?.arrayValue?.flatMap { $0["content"]?.arrayValue ?? [] } ?? []
    let imageURLs = parts.compactMap { part -> String? in
        guard part["type"]?.stringValue == "input_image" else { return nil }
        return part["image_url"]?.stringValue
    }
    #expect(imageURLs.count == 12)
    let decodedImages = imageURLs.compactMap { url -> Data? in
        guard let payload = url.split(separator: ",", maxSplits: 1).last else { return nil }
        return Data(base64Encoded: String(payload))
    }
    #expect(decodedImages.contains(Data([0xFF, 0])))
    #expect(decodedImages.contains(Data([0xFF, 11])))

    let promptText = parts.compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
    #expect(promptText.contains("every candidate exactly once in the spine"))
}
