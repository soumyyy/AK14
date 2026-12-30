@testable import CLI
@testable import Core
import Analysis
import CoreGraphics
import Director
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
        let titles = try made.compactMap { dir in
            try JSONCoding.decoder.decode(CanvasDocument.self, from: Data(contentsOf: dir.appending(path: "document.json"))).layers.first { $0.textRole == "title" }?.string?.lowercased()
        }
        #expect(titles.contains { $0.contains("lisbon") }, "the town comes from the photos' own coordinates")
        #expect(Set(titles).count >= 3, "looks made together should not all say the same thing: \(titles)")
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
        let older = try #require(try library { $0["edition"] = 1 }), newer = try #require(try library { $0["edition"] = 99 })
        #expect(older.edition < ThemeLibrary.bundled.edition && newer.edition > ThemeLibrary.bundled.edition)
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

    /// The owner's words: "just gives india india … repeats like a madman".
    @Test func nothingIsSaidOverAndOver() {
        for seed in 1...8 as ClosedRange<UInt64> {
            let story = Self.story(26, seed: seed)
            for (style, document) in StyleLibrary.documents(for: story) {
                let words = document.layers.compactMap(\.string).flatMap { $0.components(separatedBy: CharacterSet(charactersIn: "|\n")) }.map { $0.lowercased() }
                #expect(!words.contains { $0.contains("portugal") && story.facts.country == nil }, "\(style.id) names a country it was told not to")
                for name in ["lisbon", "sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"] {
                    let count = words.filter { $0.contains(name) }.count
                    #expect(count <= 2, "\(style.id), seed \(seed): says \(name) \(count) times")
                }
            }
        }
    }

    @Test func homeIsNeverTheHeadline() {
        func facts(_ places: [PlaceIndex.Place], home: String?) -> StoryFacts {
            let photos = places.indices.map { i in
                PhotoRecord(assetID: AssetID(rawValue: "h\(i)"), contentSHA256: "\(i)", sourceRelativePaths: ["\(i).jpg"], byteCount: 1, fileType: "public.jpeg", pixelWidth: 3000, pixelHeight: 4000,
                            exifOrientation: 1, metadata: CaptureMetadata(cameraModel: "iPhone", localDateTime: "2026:05:0\(1 + i % 9) 21:10:00"))
            }
            return StyleStoryBuilder.facts(photos, shownDays: Set(photos.map { String($0.metadata.localDateTime!.prefix(10)) }),
                                           places: Dictionary(uniqueKeysWithValues: zip(photos.map(\.assetID), places)), shown: Set(photos.map(\.assetID)), home: home)
        }
        func at(_ town: String, _ region: String, _ country: String = "India") -> PlaceIndex.Place { .init(town: town, region: region, country: country) }
        let across = [at("Munnar", "Kerala"), at("Jaipur", "Rajasthan"), at("Mumbai", "Maharashtra"), at("Shillong", "Meghalaya")]
        let home = facts(across, home: "India"), abroad = facts(across, home: "France")
        #expect(home.place == nil && home.country == nil && !home.titles.contains("India"))
        #expect(abroad.place == "India")
        #expect(facts([at("Munnar", "Kerala"), at("Kochi", "Kerala"), at("Munnar", "Kerala"), at("Kochi", "Kerala")], home: "India").place == "Kochi & Munnar")
        // A suburb takes its city's name when the city is in the story too.
        let index = PlaceIndex.shared
        let suburb = index.place(near: GeoPoint(latitude: 10.0119, longitude: 76.3280)), city = index.place(near: GeoPoint(latitude: 9.9399, longitude: 76.2602))
        let folded = PlaceIndex.folded([AssetID(rawValue: "a"): suburb!, AssetID(rawValue: "b"): city!])
        #expect(Set(folded.values.map(\.town)) == ["Kochi"])
        #expect(facts([at("Munnar", "Kerala")], home: "India").titles.contains("Friday night"))
    }

    @Test func eachNewEditIsItsOwn() {
        // A look with no words opens on a photo and nothing else, so it has as many openings as there are covers.
        let looks = StyleLibrary.all.filter { !["photobooth", "just-photos", "every-photo"].contains($0.id) }
        for style in looks {
            var openings: Set<String> = []
            for seed in 1...12 as ClosedRange<UInt64> {
                var story = Self.story(24, seed: 3)
                story.covers = story.photos.prefix(5).map(\.id); story.seed = seed &* 0x9E37_79B9_7F4A_7C15
                let document = style.compose(story)
let first = document.layers(onSlide: 0)
                openings.insert(([first.first { $0.kind == .photo }?.assetID?.rawValue ?? "", document.slideBackgrounds.first ?? ""] + first.compactMap(\.string)).joined(separator: "/"))
            }
            #expect(openings.count >= 8, "\(style.id) opened only \(openings.count) ways in 12 edits")
        }
    }

    // MARK: What the owner saw on the phone

    /// "A landscape photo should not be cropped into a portrait format because it takes away half of the essence."
    @Test func photosKeepTheirShape() {
        for (count, exact) in [(3, false), (9, true), (26, false), (30, true)] {
            for seed in 1...3 as ClosedRange<UInt64> {
                var story = Self.story(count, keepOrder: exact, seed: seed); story.isExact = exact
                let photos = Dictionary(uniqueKeysWithValues: story.photos.map { ($0.id, $0) })
                for (style, document) in StyleLibrary.documents(for: story) where style.id != "photobooth" {
                    // Round and heart-shaped windows are meant to crop.
                    for layer in document.layers where layer.kind == .photo && (layer.mask == nil || layer.mask == .arch) {
                        guard let p = layer.assetID.flatMap({ photos[$0] }), let crop = layer.crop else { continue }
                        let shape = layer.frame.width * Double(document.slideCount) * 1080 / (layer.frame.height * Double(document.aspect.exportHeight))
                        #expect(crop.width * crop.height > (p.isWide ? 0.74 : 0.69), "\(style.id) keeps only \(crop.width * crop.height) of \(p.id)")
                        if p.isWide { #expect(shape > 0.99, "\(style.id) stands a landscape on its end") }
                    }
                }
            }
        }
    }

    /// "A photo randomly downloaded from WhatsApp is also being included … same with random text."
    @Test func savedImagesAndPagesOfTextStayOut() async throws {
        let temp = try TempDirectory(); defer { temp.remove() }
        let folder = try temp.sub("photos")
        var own: Set<String> = []
        for i in 0..<8 {
            var exif = FixtureFactory.Exif(); exif.date = "2026:05:1\(i / 3) 1\(i % 3):05:00"
            try FixtureFactory.writeScene(to: folder.appending(path: "mine-\(i).jpg"), scene: i, exif: exif); own.insert("mine-\(i).jpg")
        }
        for i in 0..<6 {
            // What a messenger leaves: no camera, no place, and the moment it was saved.
            var exif = FixtureFactory.Exif(); exif.model = nil; exif.latitude = nil; exif.longitude = nil; exif.date = "2026:05:20 09:0\(i):00"
            try FixtureFactory.writeScene(to: folder.appending(path: "saved-\(i).jpg"), scene: 40 + i, exif: exif)
        }
        try FixtureFactory.writePage(to: folder.appending(path: "form.jpg"), lines: ["Application form", "Full name", "Date of birth", "Permanent address", "Phone number", "Signature", "Office use only", "Reference 4471"])
        func used(_ extra: [String], everyLook: Set<String> = []) async throws -> (Set<String>, String) {
            let out = temp.url.appending(path: "out\(extra.count)")
            _ = try await StylesCommand.run(StylesOptions.parse([folder.path, "--out", out.path, "--cache", temp.url.appending(path: "cache").path, "--scale", "0.1"] + extra, cwd: temp.url))
            let records = try await FolderIngester().ingest(folder: folder, options: IngestOptions(recursive: false, excludedDirectories: [])).photos
            let names = Dictionary(uniqueKeysWithValues: records.map { ($0.assetID, $0.sourceRelativePaths[0]) })
            var found: Set<String> = [], words = ""
            let looks = try FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil).filter(\.hasDirectoryPath)
            #expect((5...10).contains(looks.count), "\(looks.count) looks is not a short list")
            for dir in looks {
                let document = try JSONCoding.decoder.decode(CanvasDocument.self, from: Data(contentsOf: dir.appending(path: "document.json")))
                let shown = Set(document.layers.filter { $0.kind == .photo && $0.mask != .cutout }.compactMap { $0.assetID.flatMap { names[$0] } })
                #expect(shown.isSuperset(of: everyLook), "\(dir.lastPathComponent) left out \(everyLook.subtracting(shown))")
                found.formUnion(shown)
                words += document.layers.compactMap(\.string).joined(separator: " ") + " "
            }
            return (found, words)
        }
        let (chosen, words) = try await used([])
        #expect(!chosen.isEmpty && chosen.isSubset(of: own), "\(chosen.subtracting(own)) got in")
        #expect(!words.contains("20 May") && !words.contains("9:0"), "the day a picture was saved is not the day it was taken")
        // One saved image and the form, tapped by hand among the rest: in every look, and the other saved images still out.
        let tapped = try await used(["--include", "saved-2.jpg,form.jpg"], everyLook: ["saved-2.jpg", "form.jpg"])
        #expect(tapped.0.isSubset(of: own.union(["saved-2.jpg", "form.jpg"])), "\(tapped.0)")
        // Someone who picks every photo by hand gets every photo.
        let (picked, _) = try await used(["--exact"])
        #expect(picked.count == 15, "only \(picked.count) of 15 hand-picked images were used")
    }

    /// "If I manually select then it should be included."
    @Test func photosChosenByHandAreInEveryLook() {
        let ids = (0..<60).map { AssetID(rawValue: String(format: "h%02d", $0)) }
        // Every third one is a saved image, and all of them look the same to the machine.
        let photos = ids.enumerated().map { i, id in
            PhotoRecord(assetID: id, contentSHA256: id.rawValue, sourceRelativePaths: ["\(id.rawValue).jpg"], byteCount: 1, fileType: "public.jpeg", pixelWidth: i % 2 == 0 ? 3024 : 4032, pixelHeight: i % 2 == 0 ? 4032 : 3024, exifOrientation: 1,
                        metadata: CaptureMetadata(cameraModel: i % 3 == 0 ? nil : "iPhone", localDateTime: String(format: "2026:05:29 %02d:%02d:00", 8 + i / 6, i % 6 * 10)))
        }
        let features = Dictionary(uniqueKeysWithValues: ids.map { ($0, PhotoFeatures(assetID: $0, analyzerVersion: "test")) })
        for count in [1, 4, 12, 30, 60] {
            var options = StoryEngine.Options(); options.aspect = .portrait4x5; options.required = Set(ids.prefix(count))
            let made = StoryEngine(photos: photos, features: features, options: options) { $0 == $1 ? 0 : 0.2 }.make()
            #expect(made.looks.count >= (count > 30 ? 1 : 3), "\(count) tapped: \(made.looks.count) looks")
            for look in made.looks {
                let shown = Set(look.document.layers.filter { $0.kind == .photo && $0.mask != .cutout }.compactMap(\.assetID))
                #expect(options.required.isSubset(of: shown), "\(look.style.id) left out \(options.required.subtracting(shown).count) of \(count)")
                if let next = StyleLibrary.remix(look.style, story: made.story, from: look.document, seeds: [11, 12, 13, 14]) {
                    #expect(options.required.isSubset(of: Set(next.layers.filter { $0.kind == .photo }.compactMap(\.assetID))), "\(look.style.id) lost one in a remix")
                }
            }
        }
    }

    /// "It is putting words like mid December, what kind of sentence is that."
    @Test func onlyFactsArePrinted() {
        let furniture: Set<String> = ["dump", "issue", "day", "days", "photos", "photo", "frames", "rec", "end", "of", "roll", "greetings", "from", "total", "distance", "km", "library", "the", "sunday", "paper",
            "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "morning", "afternoon", "evening", "night", "may", "june", "jun", "am", "pm", "lisbon", "in", "and", "one", "two", "three", "four", "five",
            "mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        let quiet: Set<String> = ["ticket-stub", "sunday-paper", "riso", "the-issue"]
        for seed in 1...6 as ClosedRange<UInt64> {
            for (style, document) in StyleLibrary.documents(for: Self.story(24, seed: seed)) {
                for string in document.layers.compactMap(\.string) {
                    let words = string.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 1 }
                    for bad in ["mid", "early", "late", "lately", "swear", "refunds", "seats", "jokes", "probably"] { #expect(!words.contains(bad), "\(style.id) prints “\(string)”") }
                    if !quiet.contains(style.id), document.layers.first(where: { $0.string == string })?.kind == .text {
                        #expect(Set(words).isSubset(of: furniture), "\(style.id) prints “\(string)”")
                    }
                }
            }
        }
        func titles(_ days: [String], place: String? = nil) -> [String] {
            StoryFacts(place: place, country: nil, towns: [], days: days.enumerated().map { .init(number: $0.offset + 1, date: $0.element, town: nil, photoCount: 5, first: "\($0.element) 19:00:00", last: "\($0.element) 19:30:00") }, rollCount: 40, span: nil).titles
        }
        #expect(titles(["2026:12:12", "2026:12:13", "2026:12:14"]) == ["Three days", "December"])
        // Odds and ends from across a month are not a trip.
        #expect(titles(["2026:12:02", "2026:12:14", "2026:12:27"]) == ["December"])
        #expect(titles(["2026:12:12"], place: "Goa") == ["Goa", "Saturday evening", "Goa in December", "December"])
        #expect(titles(["2026:11:12", "2026:12:20"]) == ["2026"])
    }

    /// "Five or ten should be good enough. Other than that it's just too much."
    @Test func theChoiceIsShortAndVaried() {
        for seed in 1...5 as ClosedRange<UInt64> {
            var story = Self.story(26, seed: seed); story.covers = story.photos.prefix(6).map(\.id)
            let looks = StyleLibrary.judged(for: story)
            #expect(looks.count == StyleLibrary.offered)
            #expect(Set(looks.map(\.style.tone)).count >= 4, "one mood too many times: \(looks.map(\.style.id))")
            #expect(looks.allSatisfy { $0.verdict.score >= LookJudge.passing })
        }
    }

    /// The whole path the app takes when AI is on, with a stand-in for the model.
    @Test func aModelsOpinionOfThePhotosDecidesWhatIsUsed() async throws {
        let ids = (0..<24).map { AssetID(rawValue: String(format: "e%02d", $0)) }
        let photos = ids.enumerated().map { i, id in
            PhotoRecord(assetID: id, contentSHA256: id.rawValue, sourceRelativePaths: ["\(id.rawValue).jpg"], byteCount: 1, fileType: "public.jpeg", pixelWidth: 3024, pixelHeight: 4032, exifOrientation: 1,
                        metadata: CaptureMetadata(capturedAt: Date(timeIntervalSince1970: 1_780_000_000 + Double(i) * 1_200), cameraModel: "iPhone", localDateTime: String(format: "2026:05:29 %02d:%02d:00", 9 + i / 3, i % 3 * 20)))
        }
        let features = Dictionary(uniqueKeysWithValues: ids.map { ($0, PhotoFeatures(assetID: $0, analyzerVersion: "test")) })
        var options = StoryEngine.Options(); options.aspect = .portrait4x5
        var engine = StoryEngine(photos: photos, features: features, options: options) { $0 == $1 ? 0 : 0.9 }
        #expect(Set(engine.toScore) == Set(ids))
        let cards = engine.toScore.map { CandidateCard(assetID: $0, summary: "portrait", capturedAt: nil, triageJPEG: Data([0xFF, 0xD8]), planningJPEG: nil) }
        let model = FakeModel()
        let output = await ArtDirector.score(cards, client: ResponsesClient(transport: model), label: "a personal event", dateSpan: "a single day", brief: "the lunch")
        #expect(model.stages == ["triage"], "scoring the photos is the only thing a model is asked")
        #expect(output.triage.count == 24 && output.status == "ok")
        // Ten photos of the lunch, one of which nobody should post.
        var scores = output.triage
        for (i, id) in ids.enumerated() { scores[id]?.onBrief = i < 10; scores[id]?.safety = i == 0 ? ["sensitive"] : [] }
        engine.apply(scores)
        let story = engine.story(), used = Set(engine.looks(for: story).flatMap { $0.document.layers.compactMap { $0.kind == .photo ? $0.assetID : nil } })
        #expect(!used.isEmpty && used.isSubset(of: Set(ids[1..<10])))
        // No answer, no harm.
        var alone = StoryEngine(photos: photos, features: features, options: options) { $0 == $1 ? 0 : 0.9 }
        alone.apply([:])
        #expect(alone.looks(for: alone.story()).count == StyleLibrary.offered)
    }

    @Test func aRemixIsPlainlyDifferentAndLosesNothing() throws {
        for exact in [false, true] {
            var story = Self.story(exact ? 14 : 26, keepOrder: exact); story.isExact = exact
            story.covers = exact ? [] : story.photos.prefix(6).map(\.id)
            for look in StyleLibrary.judged(for: story, exact: exact) {
                var current = look.document
                for round in 1...3 as ClosedRange<UInt64> {
                    guard let next = StyleLibrary.remix(look.style, story: story, from: current, seeds: (1...10).map { $0 &* 7_919 &+ round &* 104_729 }) else {
                        #expect(exact, "\(look.style.id) has nothing else to offer"); break
                    }
                    #expect(next.layers != current.layers || next.slideBackgrounds != current.slideBackgrounds)
                    if exact { #expect(Set(next.layers.filter { $0.kind == .photo }.compactMap(\.assetID)).isSuperset(of: story.photos.map(\.id)), "\(look.style.id) lost a picked photo in a remix") }
                    current = next
                }
            }
        }
    }

    @Test func nobodySitsTwiceInThePhotobooth() throws {
        let booth = try #require(StyleLibrary.style("photobooth"))
        for count in [6, 7, 9, 14, 30] {
            let document = booth.compose(Self.story(count))
            let faces = document.layers.filter { $0.kind == .photo }.map { "\($0.assetID!.rawValue) \($0.crop!.x) \($0.crop!.y)" }
            #expect(Set(faces).count == faces.count, "\(count) photos: somebody sits twice")
        }
    }

    // MARK: The judge

    /// Damages a finished post in ways a person would notice at once. The judge must notice each of them too.
    @Test func theJudgeSeesWhatAPersonWould() throws {
        let story = Self.story(18, seed: 4)
        var checked: Set<LookJudge.Fault> = []
        for style in StyleLibrary.ranked(for: story).filter({ ["headline", "kraft", "silver", "the-issue", "city-guide"].contains($0.id) }) {
            let good = style.compose(story), before = LookJudge.judge(good, story: story)
            func expect(_ fault: LookJudge.Fault, _ damage: (inout CanvasDocument) -> Void) {
                var bad = good; damage(&bad)
                let after = LookJudge.judge(bad, story: story)
                #expect(after.findings.filter { $0.fault == fault }.count > before.findings.filter { $0.fault == fault }.count, "\(style.id): missed \(fault.rawValue)")
                #expect(after.score < before.score, "\(style.id): \(fault.rawValue) cost nothing")
                checked.insert(fault)
            }
            let count = Double(good.slideCount), photos = Dictionary(uniqueKeysWithValues: story.photos.map { ($0.id, $0) })
            let big = try #require(good.layers.indices.filter { good.layers[$0].kind == .photo && good.layers[$0].mask == nil && photos[good.layers[$0].assetID!]?.faces.isEmpty == false }
                .max { good.layers[$0].frame.width * good.layers[$0].frame.height < good.layers[$1].frame.width * good.layers[$1].frame.height })
            let layer = good.layers[big], crop = try #require(layer.crop), face = try #require(photos[layer.assetID!]?.faces.first?.box)
            expect(.faceCovered) { d in
                let x = layer.frame.x + (face.x - crop.x) / crop.width * layer.frame.width, y = layer.frame.y + (face.y - crop.y) / crop.height * layer.frame.height
                let w = face.width / crop.width * layer.frame.width, h = face.height / crop.height * layer.frame.height
                d.layers.append(DocumentLayer(id: "smiley", kind: .sticker, frame: UnitRect(x: x, y: y, width: w, height: h), z: 9_999, assetID: AssetID(rawValue: "art-smiley")))
            }
            expect(.faceCut) { $0.layers[big].crop = UnitRect(x: face.x + face.width / 2, y: 0, width: 1 - face.x - face.width / 2, height: 1) }
            expect(.emptyPage) { d in d.layers.removeAll { $0.kind == .photo && $0.frame.x * count >= 1 - 0.4 && ($0.frame.x + $0.frame.width) * count <= 2.4 } }
            expect(.wordsOffPage) { d in
                d.layers.append(DocumentLayer(id: "off", kind: .text, frame: UnitRect(x: 0.01, y: 0.97, width: 0.5 / count, height: 0.12), z: 9_999, string: "Munnar", size: 100, shapeKind: "line"))
            }
            expect(.wordsCollide) { d in
                for n in 0..<2 { d.layers.append(DocumentLayer(id: "clash\(n)", kind: .text, frame: UnitRect(x: 0.2 / count, y: 0.4, width: 0.5 / count, height: 0.08), z: 9_999 + n, string: "Munnar", size: 90, alignment: "left", shapeKind: "line")) }
            }
            expect(.repeatedPhoto) { d in var copy = layer; copy.id = "again"; copy.frame = UnitRect(x: (count - 1) / count, y: 0, width: 1 / count, height: 0.6); d.layers.append(copy) }
        }
        #expect(checked.count == 6)
    }

    @Test func theJudgePicksABetterVersionThanChance() {
        var gained = 0.0, looks = 0
        for seed in 1...4 as ClosedRange<UInt64> {
            var story = Self.story(26, seed: seed &* 77)
            story.covers = story.photos.prefix(6).map(\.id)
            let judged = StyleLibrary.judged(for: story)
            #expect(judged.count == StyleLibrary.offered)
            for look in judged {
                let first = LookJudge.judge(look.style.compose(story), story: story)
                gained += (look.verdict.score + look.verdict.merit) - (first.score + first.merit); looks += 1
            }
            // Judged or not, the covers still differ, and the same story still gives the same answer.
            let openers = judged.compactMap { $0.document.layers.first { $0.kind == .photo }?.assetID }
            #expect(Set(openers).count >= 4)
            #expect(StyleLibrary.judged(for: story).map(\.document) == judged.map(\.document))
        }
        #expect(gained / Double(looks) > 1, "judging gained only \(gained / Double(looks)) points a look")
    }

    @Test func everyHandPickedPhotoHasAHome() {
        for count in [21, 30, 60, 100, 200] {
            var story = Self.story(count, keepOrder: true); story.isExact = true
            let looks = StyleLibrary.judged(for: story, exact: true)
            #expect(!looks.isEmpty, "\(count) picked photos have no look")
            for look in looks {
                let used = look.document.layers.filter { $0.kind == .photo }.compactMap(\.assetID)
                #expect(Set(used).isSuperset(of: story.photos.map(\.id)), "\(look.style.id) dropped one of \(count)")
                #expect(look.document.slideCount <= 20)
            }
        }
    }

    @Test func aTiltedPrintIsDrawnOnBothSidesOfACut() {
        // The bare frame stops short of the cut; its paper and its tilt do not.
        let layer = DocumentLayer(id: "a", kind: .photo, frame: UnitRect(x: 0.2, y: 0.3, width: 0.295, height: 0.4), rotation: 6, slideHint: 0, assetID: AssetID(rawValue: "x"), mount: .polaroid)
        let document = CanvasDocument(id: "d", aspect: .portrait4x5, slideCount: 2, seamless: true, layers: [layer])
        #expect(document.layers(onSlide: 0).count == 1 && document.layers(onSlide: 1).count == 1)
    }
}
