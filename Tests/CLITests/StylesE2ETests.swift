@testable import CLI
@testable import Core
import CoreGraphics
import Foundation
@testable import Render
import TestSupport
import Testing

@Suite struct StylesE2ETests {
    /// A story of made-up photos: people at different places in the frame, wide views, details, over several days.
    private static func story(_ count: Int, aspect: CarouselAspect = .portrait4x5, keepOrder: Bool = false, seed: UInt64 = 5) -> StyleStory {
        var rng = SeededRandom(seed: seed)
        let photos = (0..<count).map { i -> StylePhoto in
            var f = PhotoFeatures(assetID: AssetID(rawValue: "p\(i)"), analyzerVersion: "test")
            let wide = i % 3 == 1, kind: StylePhoto.Kind = i % 4 == 3 ? .place : i % 7 == 5 ? .detail : .people
            if kind == .people {
                for person in 0..<(1 + i % 3) {
                    let x = min(0.8, rng.range(0.12, 0.3) + Double(person) * 0.22), y = rng.range(0.25, 0.4)
                    f.humans.append(UnitRect(x: x, y: y, width: 0.18, height: 0.55))
                    f.faces.append(FaceRegion(box: UnitRect(x: x + 0.05, y: y + 0.02, width: 0.08, height: 0.09), captureQuality: 0.6))
                }
            }
            f.color = ColorProfile(l: 50, a: rng.range(-30, 30), b: rng.range(-30, 30), saturation: 0.3, warmth: 0, contrast: 0.2)
            f.meanLuminance = 0.5
            return StylePhoto(id: f.assetID, aspect: wide ? 1.33 : 0.75, pixelWidth: wide ? 4032 : 3024, pixelHeight: wide ? 3024 : 4032, features: f,
                              strength: 0.7, kind: kind, local: String(format: "2026:05:%02d %02d:15:00", 10 + i / 6, 8 + i % 12), town: i % 5 == 0 ? nil : "Lisbon", day: i / 6 + 1)
        }
        let days = (0...max(0, (count - 1) / 6)).map { StoryFacts.Day(number: $0 + 1, date: "2026:05:\(10 + $0)", town: "Lisbon", photoCount: 40, first: "2026:05:\(10 + $0) 07:10:00", last: "2026:05:\(10 + $0) 22:40:00") }
        var story = StyleStory(photos: photos, facts: StoryFacts(place: "Lisbon", country: "Portugal", towns: ["Lisbon"], days: days, rollCount: 240, span: 40), seed: seed, aspect: aspect)
        story.keepOrder = keepOrder
        return story
    }

    @Test func everyLookHoldsItsPromisesAtEverySize() {
        for count in [1, 2, 3, 5, 8, 9, 13, 20, 26, 40] {
            for keepOrder in [false, true] {
                for aspect in [CarouselAspect.portrait4x5, .portrait3x4] {
                    let story = Self.story(count, aspect: aspect, keepOrder: keepOrder, seed: UInt64(count * 31 + 7))
                    let photos = Dictionary(uniqueKeysWithValues: story.photos.map { ($0.id, $0) })
                    let looks = StyleLibrary.documents(for: story)
                    #expect(looks.count >= 8, "\(count) photos should suit most looks")
                    for (style, document) in looks {
                        let name = "\(style.id), \(count) photos, keepOrder \(keepOrder), \(aspect.rawValue)"
                        #expect((1...20).contains(document.slideCount), "\(name): \(document.slideCount) slides")
                        #expect(document.slideBackgrounds.count == document.slideCount, "\(name)")
                        for slide in 0..<document.slideCount {
                            #expect(document.layers(onSlide: slide).contains { $0.kind == .photo || $0.assetID?.rawValue == "art-receipt" }, "\(name): slide \(slide + 1) has no photo")
                        }
                        for layer in document.layers where layer.kind == .photo && layer.mask != .cutout {
                            guard let p = layer.assetID.flatMap({ photos[$0] }), let crop = layer.crop else { continue }
                            #expect(crop.x >= -0.001 && crop.y >= -0.001 && crop.x + crop.width <= 1.001 && crop.y + crop.height <= 1.001, "\(name): crop leaves the photo")
                            for seam in 1..<max(2, document.slideCount) {
                                let x = Double(seam) / Double(document.slideCount)
                                guard x > layer.frame.x + 1e-6, x < layer.frame.x + layer.frame.width - 1e-6 else { continue }
                                let inPhoto = crop.x + (x - layer.frame.x) / layer.frame.width * crop.width
                                #expect(!CropPlanner.cutsPerson(atX: inPhoto, p.features), "\(name): a cut runs through someone in \(p.id)")
                            }
                        }
                        // The same story always gives the same post.
                        #expect(style.compose(story) == document, "\(name) is not repeatable")
                    }
                    if keepOrder {
                        var exact = story; exact.isExact = true
                        for (style, document) in StyleLibrary.documents(for: exact, exact: true) {
                            let used = Set(document.layers.filter { $0.kind == .photo }.compactMap(\.assetID))
                            #expect(used.isSuperset(of: photos.keys), "\(style.id) dropped a photo from an exact set")
                        }
                        #expect(count > 20 || !StyleLibrary.documents(for: exact, exact: true).isEmpty, "no look can hold \(count) photos exactly")
                    }
                }
            }
        }
    }

    @Test func noStickerOrWordCoversAFace() {
        for seed in 1...6 as ClosedRange<UInt64> {
            let story = Self.story(24, seed: seed), photos = Dictionary(uniqueKeysWithValues: story.photos.map { ($0.id, $0) })
            for (style, document) in StyleLibrary.documents(for: story) where !["photobooth", "contact-sheet"].contains(style.id) {
                let W = Double(document.slideCount) * 1080, H = Double(document.aspect.exportHeight)
                func box(_ f: UnitRect) -> Box { Box(x: f.x * W, y: f.y * H, w: f.width * W, h: f.height * H) }
                for (index, layer) in document.layers.enumerated() where layer.kind == .photo && layer.mask == nil {
                    guard let p = layer.assetID.flatMap({ photos[$0] }), let crop = layer.crop else { continue }
                    for face in CropPlanner.facesOnCanvas(p.features, crop: crop, frame: box(layer.frame)) {
                        for above in document.layers[(index + 1)...] where above.kind == .text || (above.kind == .sticker && !above.locked) {
                            let covered = box(above.frame).intersection(face).area / max(1, face.area)
                            #expect(covered < 0.35, "\(style.id), seed \(seed): \(above.id) covers a face in \(p.id)")
                        }
                    }
                }
            }
        }
    }

    @Test func aFolderBecomesEveryLookOnDisk() async throws {
        let temp = try TempDirectory(); defer { temp.remove() }
        let folder = try temp.sub("photos")
        for i in 0..<9 {
            var exif = FixtureFactory.Exif()
            exif.date = "2026:05:\(10 + i / 3) 1\(i % 3):05:00"
            exif.latitude = 38.7223; exif.longitude = -9.1393
            try FixtureFactory.writeScene(to: folder.appending(path: "photo-\(i).jpg"), scene: i, exif: exif)
        }
        let out = temp.url.appending(path: "styles")
        let options = try StylesOptions.parse([folder.path, "--out", out.path, "--cache", temp.url.appending(path: "cache").path, "--scale", "0.2", "--exact"], cwd: temp.url)
        _ = try await StylesCommand.run(options)
        let made = try FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil).filter(\.hasDirectoryPath)
        #expect(made.count >= 6)
        for dir in made {
            let document = try JSONCoding.decoder.decode(CanvasDocument.self, from: Data(contentsOf: dir.appending(path: "document.json")))
            let slides = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("slide-") }
            #expect(slides.count == document.slideCount)
            #expect(Set(document.layers.filter { $0.kind == .photo }.compactMap(\.assetID)).count == 9)
        }
        let kraft = try JSONCoding.decoder.decode(CanvasDocument.self, from: Data(contentsOf: out.appending(path: "kraft/document.json")))
        #expect(kraft.layers.contains { $0.textRole == "title" && $0.string == "Lisbon" }, "the town comes from the photos' own coordinates")
    }

    @Test func theThemeFileIsSound() throws {
        let library = try ThemeLibrary.load()
        #expect(library.themes.count >= 12)
        #expect(library.skipped == [])
        #expect(library.problems(fontIDs: Set(BundledFonts.registeredIDs)) == [])
        #expect(Set(StyleLibrary.all.map(\.id)).count == StyleLibrary.all.count, "two looks share an id")
    }

    @Test func aBadThemeFileCostsOnlyItsBadThemes() throws {
        let url = try #require(Bundle.allBundles.lazy.compactMap { $0.url(forResource: "themes", withExtension: "json") }.first ?? Self.source("Sources/Core/Resources/themes.json"))
        let good = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]), fonts = Set(BundledFonts.registeredIDs)
        func library(_ change: (inout [String: Any]) -> Void) throws -> ThemeLibrary? {
            var file = good; change(&file)
            return try ThemeLibrary(data: JSONSerialization.data(withJSONObject: file)).usable(fontIDs: fonts)
        }
        let count = try #require(good["themes"] as? [[String: Any]]).count
        func editFirst(_ key: String, _ value: Any?) -> (inout [String: Any]) -> Void {
            { file in var themes = file["themes"] as! [[String: Any]]; themes[0][key] = value; file["themes"] = themes }
        }
        #expect(try library { _ in }?.themes.count == count)
        // A font this build does not carry, a mood it has not heard of, a missing field, an unknown page, a bad colour.
        #expect(try library(editFirst("fonts", ["display": "font-from-the-future", "script": "font-inter", "text": "font-inter", "mono": "font-inter"]))?.themes.count == count - 1)
        #expect(try library(editFirst("tone", "vaporwave"))?.themes.count == count - 1)
        #expect(try library(editFirst("ink", nil))?.themes.count == count - 1)
        #expect(try library(editFirst("pages", ["no-such-page"]))?.themes.count == count - 1)
        #expect(try library(editFirst("ink", "red"))?.themes.count == count - 1)
        // A format from a later release is left alone, and so is something that is not a theme file.
        #expect(try library { $0["version"] = 2 } == nil)
        #expect(throws: (any Error).self) { try ThemeLibrary(data: Data("<html>".utf8)) }
        let retired = try #require(try library { $0["retired"] = ["kraft", "noir"] })
        #expect(retired.retired == ["kraft", "noir"])
    }
    private static func source(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: path)
    }

    /// Runs against the deployed Worker: AK14_LIVE_THEMES=1 swift test --filter theDeployedWorker
    @Test(.enabled(if: ProcessInfo.processInfo.environment["AK14_LIVE_THEMES"] == "1"))
    func theDeployedWorkerUpdatesTheApp() async throws {
        let temp = try TempDirectory(); defer { temp.remove(); ThemeLibrary.install(nil) }
        let url = try #require(URL(string: "https://ak14-api.soumyamaheshwari1234.workers.dev/v1/themes"))
        guard case .updated(let count) = await ThemeUpdates.refresh(from: url, savingTo: temp.url) else { Issue.record("no themes arrived"); return }
        #expect(count >= 12 && ThemeLibrary.current.themes.count == count)
        #expect(await ThemeUpdates.refresh(from: url, savingTo: temp.url) == .unchanged)
        // The next launch, offline.
        ThemeLibrary.install(nil)
        ThemeUpdates.useSaved(in: temp.url)
        #expect(ThemeLibrary.current.themes.count == count)
        #expect(await ThemeUpdates.refresh(from: url.deletingLastPathComponent().appending(path: "nothing-here"), savingTo: temp.url) == .unreachable)
        #expect(ThemeLibrary.current.themes.count == count)
    }

    @Test func theWorkerServesTheThemesTheAppShips() throws {
        #expect(try Data(contentsOf: Self.source("backend/worker/src/themes.json")) == Data(contentsOf: Self.source("Sources/Core/Resources/themes.json")),
                "run: npm --prefix backend/worker run sync-themes")
    }

    @Test func aTiltedPrintIsDrawnOnBothSidesOfACut() {
        // The bare frame stops short of the cut; its paper and its tilt do not.
        let layer = DocumentLayer(id: "a", kind: .photo, frame: UnitRect(x: 0.2, y: 0.3, width: 0.295, height: 0.4), rotation: 6, slideHint: 0, assetID: AssetID(rawValue: "x"), mount: .polaroid)
        let document = CanvasDocument(id: "d", aspect: .portrait4x5, slideCount: 2, seamless: true, layers: [layer])
        #expect(document.layers(onSlide: 0).count == 1 && document.layers(onSlide: 1).count == 1)
    }
}
