import Analysis
import Core
import CoreGraphics
import Foundation
import ImageIO
import Render
import UniformTypeIdentifiers

struct StylesOptions: Sendable, Equatable {
    var folder: URL
    var out: URL
    /// A finished run whose model scores and cover are reused. Without one the choice is made on device.
    var plan: URL?
    var only: [String] = []
    var scale = 0.5
    var limit = 26
    var aspect = CarouselAspect.portrait4x5
    /// Use every photo in the folder, in file-name order.
    var exact = false
    /// A different number makes a different edit of the same photos.
    var seed: UInt64?
    var cache: URL

    static func parse(_ rest: [String], cwd: URL) throws -> StylesOptions {
        func path(_ s: String) -> URL { URL(fileURLWithPath: s, relativeTo: cwd).standardizedFileURL }
        var folder: URL?, out: URL?, i = 0
        var options = StylesOptions(folder: cwd, out: cwd, cache: path(".ak14-cache"))
        while i < rest.count {
            let flag = rest[i]
            guard flag.hasPrefix("--") else { folder = path(flag); i += 1; continue }
            if flag == "--exact" { options.exact = true; i += 1; continue }
            guard i + 1 < rest.count else { throw ArgumentError.missingValue(flag) }
            let value = rest[i + 1]; i += 2
            switch flag {
            case "--out": out = path(value)
            case "--plan": options.plan = path(value)
            case "--cache": options.cache = path(value)
            case "--only":
                options.only = value.split(separator: ",").map(String.init)
                if let unknown = options.only.first(where: { StyleLibrary.style($0) == nil }) {
                    throw ArgumentError.invalidValue(flag, "no style \(unknown); there is \(StyleLibrary.all.map(\.id).joined(separator: ", "))")
                }
            case "--scale":
                guard let n = Double(value), n >= 0.1, n <= 1 else { throw ArgumentError.invalidValue(flag, value) }
                options.scale = n
            case "--aspect":
                guard let aspect = CarouselAspect(rawValue: value) else { throw ArgumentError.invalidValue(flag, value) }
                options.aspect = aspect
            case "--seed":
                guard let n = UInt64(value) else { throw ArgumentError.invalidValue(flag, value) }
                options.seed = n
            case "--limit":
                guard let n = Int(value), n >= 1 else { throw ArgumentError.invalidValue(flag, value) }
                options.limit = n
            default: throw ArgumentError.unknownCommand("styles \(flag)")
            }
        }
        guard let folder else { throw ArgumentError.missingSource }
        guard let out else { throw ArgumentError.missingValue("--out") }
        options.folder = folder; options.out = out
        return options
    }
}

/// Every look, on one folder, with no model call: `<out>/<style>/slide-NN.png`, the editable document, and one
/// strip per style.
enum StylesCommand {
    static func run(_ options: StylesOptions) async throws -> URL {
        let folder = options.folder.resolvingSymlinksInPath()
        let ingest = try await FolderIngester().ingest(folder: folder, options: IngestOptions(recursive: false, excludedDirectories: [options.cache, options.out]))
        let photos = ingest.photos
        let features = try await analyse(photos, folder: folder, cache: options.cache)
        let index = FeaturePrintIndex(cacheRoot: options.cache, features: features)
        var ranked = ReductionResult.reduce(photos: photos, features: features, distance: index.distance, config: ReductionConfig()).ranked
        var request = StyleStoryBuilder.Request(photos: photos, features: features, ranked: ranked, aspect: options.aspect)
        if options.exact {
            request.exact = photos.sorted { $0.sourceRelativePaths[0] < $1.sourceRelativePaths[0] }.map(\.assetID)
            request.keepOrder = true
        }
        if let plan = options.plan {
            let decoder = JSONCoding.decoder
            struct Director: Decodable { let triage: [String: TriageScore]? }
            if let data = try? Data(contentsOf: plan.appending(path: "cache/reduction.json")), let stored = try? decoder.decode(ReductionResult.self, from: data) {
                var scores = Dictionary(stored.planningPool.compactMap { r in r.triage.map { (r.assetID, $0) } }, uniquingKeysWith: { a, _ in a })
                if let raw = try? Data(contentsOf: plan.appending(path: "plans/director.json")), let director = try? decoder.decode(Director.self, from: raw) {
                    for (id, score) in director.triage ?? [:] { scores[AssetID(rawValue: id)] = score }
                }
                ranked = CandidateRanker.applyTriage(ranked, triage: scores, config: ReductionConfig())
                request.ranked = ranked
                request.preferred = Set(stored.planningPool.map(\.assetID))
            }
            if let raw = try? Data(contentsOf: plan.appending(path: "plans/c1.json")), let c1 = try? decoder.decode(CarouselPlan.self, from: raw) {
                request.cover = c1.slides.first?.photos.first?.assetID
            }
        }
        request.limit = options.limit
        request.seed = SeededRandom.seed(photos.map(\.assetID.rawValue).sorted().joined(), options.seed.map(String.init) ?? "")
        let story = StyleStoryBuilder.build(request, distance: index.distance)
        let looks = options.only.isEmpty ? StyleLibrary.documents(for: story, exact: options.exact)
            : options.only.compactMap(StyleLibrary.style).map { ($0, $0.compose(story)) }
        try FileManager.default.createDirectory(at: options.out, withIntermediateDirectories: true)
        let records = Dictionary(uniqueKeysWithValues: photos.map { ($0.assetID, $0) })
        log("\(story.facts.title): \(story.photos.count) of \(photos.count) photos, \(story.facts.days.count) days, \(story.facts.towns.joined(separator: ", "))")
        for (style, document) in looks {
            let start = ContinuousClock().now, dir = options.out.appending(path: style.id)
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try JSONCoding.encoder.encode(document).write(to: dir.appending(path: "document.json"))
            let slides = try await Array(0..<document.slideCount).concurrentMap(limit: 4) { slide -> URL in
                let image = try DocumentRenderer().previewSlide(document, slide: slide, scale: options.scale, photos: records) { folder.appending(path: $0.sourceRelativePaths[0]) }
                let url = dir.appending(path: String(format: "slide-%02d.png", slide + 1))
                guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw RenderError.encodeFailed(url.path) }
                CGImageDestinationAddImage(destination, image, nil)
                guard CGImageDestinationFinalize(destination) else { throw RenderError.encodeFailed(url.path) }
                return url
            }
            try StripRenderer().strip(slides: slides, height: 520, quality: 0.82).write(to: options.out.appending(path: "\(style.id).jpg"))
            log("\(style.name): \(document.slideCount) slides, \(Set(document.layers.compactMap { $0.kind == .photo ? $0.assetID : nil }).count) photos, \((ContinuousClock().now - start).formatted())")
        }
        return options.out
    }

    private static func analyse(_ photos: [PhotoRecord], folder: URL, cache root: URL) async throws -> [AssetID: PhotoFeatures] {
        let store = AnalysisCache(root: root, analyzerVersion: "\(VisionAnalyzer.version)+\(Thumbnailer.version)")
        let thumbnailer = Thumbnailer(cacheRoot: root), analyzer = VisionAnalyzer(cacheRoot: root)
        let found = try await photos.concurrentMap(limit: 4) { p -> PhotoFeatures? in
            if let cached = store.load(sha: p.contentSHA256) { return cached }
            guard let thumb = try? thumbnailer.thumbnail(sha: p.contentSHA256, source: folder.appending(path: p.sourceRelativePaths[0]), tier: .analysis) else { return nil }
            let features = await analyzer.analyze(p, thumbnailURL: thumb)
            if features.failures.isEmpty { try? store.store(features, sha: p.contentSHA256) }
            return features
        }
        return Dictionary(uniqueKeysWithValues: found.compactMap { $0 }.map { ($0.assetID, $0) })
    }
    private static func log(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
}
