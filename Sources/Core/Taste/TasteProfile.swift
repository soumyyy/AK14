import Foundation

/// What one person keeps and cuts, counted by plain photo traits (how many people, how close the
/// faces, the frame's shape, the setting). It is learned on the device from the run's own log:
/// photos in a carousel they exported count as kept, photos they deleted or replaced as cut. The
/// ranker reads it as its user signal, so the next shortlist leans toward what was kept.
/// No photo, face or file name is stored: only trait tallies.
public struct TasteProfile: Codable, Sendable, Equatable {
    public struct Tally: Codable, Sendable, Equatable {
        public var kept = 0.0, cut = 0.0
        public init(kept: Double = 0, cut: Double = 0) { self.kept = kept; self.cut = cut }
    }

    public var traits: [String: Tally] = [:]
    /// Runs already counted, so learning a run twice changes nothing.
    public var learnedRuns: [String] = []

    public init() {}

    public var isEmpty: Bool { traits.isEmpty }

    public static func traits(of features: PhotoFeatures?, record: PhotoRecord?) -> [String] {
        var out: [String] = []
        let faces = features?.faces ?? []
        out.append("people:" + (faces.isEmpty ? "none" : faces.count == 1 ? "one" : faces.count <= 3 ? "few" : "crowd"))
        if let largest = faces.map(\.box.height).max() {
            out.append("faces:" + (largest >= 0.18 ? "close" : largest >= 0.07 ? "mid" : "far"))
        }
        if let record, record.pixelHeight > 0 {
            let aspect = Double(record.pixelWidth) / Double(record.pixelHeight)
            out.append("frame:" + (aspect > 1.1 ? "wide" : aspect < 0.9 ? "tall" : "square"))
        }
        out += SceneKinship.settings(features).map { "setting:\($0.rawValue)" }.sorted()
        return out
    }

    public mutating func count(kept: [[String]], cut: [[String]]) {
        for photo in kept { for trait in photo { traits[trait, default: Tally()].kept += 1 } }
        for photo in cut { for trait in photo { traits[trait, default: Tally()].cut += 1 } }
    }

    /// 0 (always cut) to 1 (always kept), 0.5 when this person has shown no leaning. Each trait
    /// needs two observations before it counts, and is smoothed so one export cannot swing it.
    public func signal(for photo: [String]) -> Double {
        let rates = photo.compactMap { trait -> Double? in
            guard let tally = traits[trait], tally.kept + tally.cut >= 2 else { return nil }
            return (tally.kept + 1) / (tally.kept + tally.cut + 2)
        }
        return rates.isEmpty ? 0.5 : rates.reduce(0, +) / Double(rates.count)
    }

    /// Reads one run's interaction log. Returns false when the run was already counted or holds
    /// nothing to learn from (no export).
    @discardableResult
    public mutating func learn(runDirectory: URL) -> Bool {
        let runID = runDirectory.standardizedFileURL.lastPathComponent
        guard !learnedRuns.contains(runID) else { return false }
        let events = InteractionLog(url: runDirectory.appending(path: "interaction-events.jsonl")).read()
        guard let exported = events.last(where: { $0.event == "design_exported" && !($0.assetIDs ?? []).isEmpty }),
              let kept = exported.assetIDs else { return false }
        let store = RunStore.open(runDirectory)
        guard let list = try? store.read([PhotoFeatures].self, from: "cache/features.json") else { return false }
        let features = Dictionary(list.map { ($0.assetID, $0) }, uniquingKeysWith: { a, _ in a })
        // The CLI stores the whole ingest result; the app stores the photo list.
        let photos = (try? store.read(IngestResult.self, from: "input-index.json"))?.photos
            ?? (try? store.read([PhotoRecord].self, from: "input-index.json")) ?? []
        let records = Dictionary(photos.map { ($0.assetID, $0) }, uniquingKeysWith: { a, _ in a })
        // Cut: photos the person took out of the option they went on to export.
        var cut: Set<AssetID> = []
        for event in events where event.conceptID == exported.conceptID {
            guard ["photo_replaced", "layer_deleted", "slide_removed"].contains(event.event) else { continue }
            cut.formUnion((event.before ?? []).map { AssetID(rawValue: $0) }.filter { features[$0] != nil })
        }
        cut.subtract(kept)
        let describe = { (id: AssetID) in Self.traits(of: features[id], record: records[id]) }
        count(kept: Set(kept).sorted().map(describe), cut: cut.sorted().map(describe))
        learnedRuns.append(runID)
        return true
    }

    public static func load(_ url: URL) -> TasteProfile {
        (try? JSONCoding.decoder.decode(TasteProfile.self, from: Data(contentsOf: url))) ?? TasteProfile()
    }

    public func save(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONCoding.encoder.encode(self).write(to: url, options: .atomic)
    }
}
