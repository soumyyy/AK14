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
    /// File names chosen by hand; the rest is up to the app.
    var include: Set<String> = []
    /// A different number makes a different edit of the same photos.
    var seed: UInt64?
    /// Show every look once, unjudged.
    var raw = false
    /// How many looks to show.
    var show = StyleLibrary.offered
    var cache: URL

    static func parse(_ rest: [String], cwd: URL) throws -> StylesOptions {
        func path(_ s: String) -> URL { URL(fileURLWithPath: s, relativeTo: cwd).standardizedFileURL }
        var folder: URL?, out: URL?, i = 0
        var options = StylesOptions(folder: cwd, out: cwd, cache: path(".ak14-cache"))
        while i < rest.count {
            let flag = rest[i]
            guard flag.hasPrefix("--") else { folder = path(flag); i += 1; continue }
            if flag == "--exact" { options.exact = true; i += 1; continue }
            if flag == "--no-judge" { options.raw = true; i += 1; continue }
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
            case "--include": options.include = Set(value.split(separator: ",").map(String.init))
            case "--show":
                guard let n = Int(value), n >= 1 else { throw ArgumentError.invalidValue(flag, value) }
                options.show = n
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
        let features = try await analyse(ingest.photos, folder: folder, cache: options.cache)
        let index = FeaturePrintIndex(cacheRoot: options.cache, features: features)
        var setup = StoryEngine.Options()
        setup.aspect = options.aspect; setup.exact = options.exact; setup.keepOrder = options.exact
        setup.required = Set(ingest.photos.filter { !options.include.isDisjoint(with: $0.sourceRelativePaths) }.map(\.assetID))
        setup.limit = options.limit; setup.show = options.show
        setup.seed = SeededRandom.seed(ingest.photos.map(\.assetID.rawValue).sorted().joined(), options.seed.map(String.init) ?? "")
        var engine = StoryEngine(photos: ingest.photos.sorted { $0.sourceRelativePaths[0] < $1.sourceRelativePaths[0] }, features: features, options: setup, distance: index.distance)
        let photos = engine.photos
        if photos.count < ingest.photos.count { log("\(ingest.photos.count - photos.count) saved images, screenshots and pages of text left out") }
        var cover: AssetID?, preferred: Set<AssetID> = []
        if let plan = options.plan {
            let decoder = JSONCoding.decoder
            struct Director: Decodable { let triage: [String: TriageScore]? }
            if let data = try? Data(contentsOf: plan.appending(path: "cache/reduction.json")), let stored = try? decoder.decode(ReductionResult.self, from: data) {
                var scores = Dictionary(stored.planningPool.compactMap { r in r.triage.map { (r.assetID, $0) } }, uniquingKeysWith: { a, _ in a })
                if let raw = try? Data(contentsOf: plan.appending(path: "plans/director.json")), let director = try? decoder.decode(Director.self, from: raw) {
                    for (id, score) in director.triage ?? [:] { scores[AssetID(rawValue: id)] = score }
                }
                engine.apply(scores)
                preferred = Set(stored.planningPool.map(\.assetID))
            }
            if let raw = try? Data(contentsOf: plan.appending(path: "plans/c1.json")), let c1 = try? decoder.decode(CarouselPlan.self, from: raw) {
                cover = c1.slides.first?.photos.first?.assetID
            }
        }
        let clock = ContinuousClock(), started = clock.now
        let made = engine.make(cover: cover, preferred: preferred), story = made.story
        let judged = options.raw || !options.only.isEmpty ? [] : made.looks
        let looks = !options.only.isEmpty ? options.only.compactMap(StyleLibrary.style).map { ($0, $0.compose(story)) }
            : options.raw ? StyleLibrary.documents(for: story, exact: options.exact) : judged.map { ($0.style, $0.document) }
        if !judged.isEmpty {
            log("judged in \((clock.now - started).formatted(.units(allowed: [.seconds, .milliseconds]))); \(judged.count) looks shown")
            for look in judged {
                log(String(format: "  %3.0f +%2.0f  ", look.verdict.score, look.verdict.merit) + look.style.name + "  " + look.verdict.findings.sorted { $0.cost > $1.cost }.prefix(4).map { "\($0.fault.rawValue)@\($0.slide + 1)" }.joined(separator: " "))
            }
        }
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
