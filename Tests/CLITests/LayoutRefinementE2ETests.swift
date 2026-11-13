import Core
import Foundation
import Render
import Testing
import TestSupport
import ImageIO
import CoreText
@testable import Render

@Suite struct LayoutRefinementE2ETests {
    @Test func fullCoverTitleSurvivesItsActualFontAndTwoLineBox() throws {
        let title = "Mist, tea, together"
        let layer = DocumentLayer(id: "title", kind: .text,
            frame: UnitRect(x: 0.08, y: 0.08, width: 0.72, height: 0.17), slideHint: 0,
            string: title, fontID: "font-pinyonscript", size: 148.5, colour: "#1A1A1A",
            alignment: "left", lineHeight: -11.88, textRole: "title", lineCount: 2)
        let rect = CGRect(x: 86.4, y: 1012.5, width: 777.6, height: 229.5)
        let frame = DocumentRenderer().textFrame(layer, rect: rect)
        #expect(CTFrameGetVisibleStringRange(frame).length == (title as NSString).length)
        #expect(CFArrayGetCount(CTFrameGetLines(frame)) <= 2)
        let document = CanvasDocument(id: "title-regression", aspect: .portrait4x5, slideCount: 1,
            seamless: false, background: .colour("#FFFFFF"), layers: [layer], seed: "0")
        let restored = try JSONDecoder().decode(CanvasDocument.self, from: JSONEncoder().encode(document))
        let tmp = try TempDirectory(); defer { tmp.remove() }
        let preview = try DocumentRenderer().render(document, photos: [:], sourceFolder: tmp.url, outputDirectory: tmp.sub("preview"))
        let exported = try DocumentRenderer().render(restored, photos: [:], sourceFolder: tmp.url, outputDirectory: tmp.sub("export"))
        #expect(preview.failures.isEmpty && exported.failures.isEmpty)
        #expect(try Data(contentsOf: tmp.url.appending(path: "preview/slide-01.png")) == Data(contentsOf: tmp.url.appending(path: "export/slide-01.png")))
    }

    @Test func bundledLandscapePagesKeepWideGroupFacesAndRequiredOrder() throws {
        let library = try StylePackLoader.loadDesignedPages()
        #expect(library.validationError() == nil)
        let records = [photo("wide-group", aspect: 4.0 / 3), photo("wide-candid", aspect: 4.0 / 3)]
        let ids = records.map(\.assetID)
        var features: [AssetID: PhotoFeatures] = [:]
        for id in ids {
            var f = PhotoFeatures(assetID: id, analyzerVersion: "fixture")
            f.faces = [FaceRegion(box: UnitRect(x: 0.01, y: 0.25, width: 0.12, height: 0.3), captureQuality: 0.8),
                       FaceRegion(box: UnitRect(x: 0.87, y: 0.25, width: 0.12, height: 0.3), captureQuality: 0.8)]
            features[id] = f
        }
        let ctx = CompositionContext(aspect: .portrait4x5,
            photos: Dictionary(uniqueKeysWithValues: records.map { ($0.assetID, $0) }), features: features,
            triage: [:], flagged: [], sequenceIntent: [:], stylePack: try StylePackLoader.load(), maxSlides: 2,
            exactSet: true, keepOrder: true, pages: library.sets)
        let direction = Direction(brief: "Wide group moments", style: .baseline, coverAssetID: ids[0], orderedAssetIDs: ids,
            moments: ids.map { .init(label: "moment", photos: [$0], mustInclude: [$0], size: "1") },
            coverCandidates: [ids[0]])
        let result = try #require(PageSearch.search(direction, id: "c1", family: "5", pages: library.sets, context: ctx, seed: 8))
        #expect(result.whiteCards == 0)
        #expect(result.plan.photoAssetIDs == ids)
        // Faces at both edges rule out any crop, so the whole frame goes on the shared wide page.
        #expect(result.plan.slides.contains { $0.placement?.pageID == "ak14-house-wide-45" })
        let resolved = LayoutResolver.resolve(result.plan, context: LayoutContext(aspect: ctx.aspect,
            photos: ctx.photos, features: features, stylePack: ctx.stylePack, seed: 8, pages: library.sets, keepOrder: true))
        let photos = resolved.slides.flatMap(\.elements).filter { $0.kind == .photo }
        #expect(photos.count == 2)
        for element in photos {
            let crop = try #require(element.crop)
            let id = try #require(element.assetID)
            #expect(crop.width * crop.height > 0.98)
            #expect(CropPlanner.facesFit(features[id], crop: crop))
            #expect(element.frame.width >= 0.9)
        }
    }

    @Test func leadingCandidUsesTheLargerSlotWithoutOverridingInputOrder() throws {
        let cover = photo("opener", aspect: 0.75)
        let lead = photo("lead", aspect: 4.0 / 3)
        let detail = photo("detail", aspect: 4.0 / 3)
        let coverPage = page("cover", slotAspect: 0.75,
                             frame: UnitRect(x: 0, y: 0, width: 1, height: 1), cover: true)
        let small = DesignedSet.Slot(frame: UnitRect(x: 0.1, y: 0.7, width: 0.35, height: 0.21),
                                     aspect: 4.0 / 3, z: 0, crossesSeam: false, roleHint: "detail")
        let large = DesignedSet.Slot(frame: UnitRect(x: 0.1, y: 0.1, width: 0.8, height: 0.48),
                                     aspect: 4.0 / 3, z: 1, crossesSeam: false, roleHint: "hero")
        let body = DesignedSet(id: "lead-and-note", sourceRef: "layout-refinement", aspect: .portrait4x5,
                              slideCount: 1, background: "#FFFFFF", slots: [small, large], family: "A",
                              sourceTemplate: "lead-and-note", pageIndex: 0, pageRole: "grid", coverCapable: false)
        let records = Dictionary(uniqueKeysWithValues: [cover, lead, detail].map { ($0.assetID, $0) })
        var features: [AssetID: PhotoFeatures] = [:]
        for record in [lead, detail] {
            var feature = PhotoFeatures(assetID: record.assetID, analyzerVersion: "fixture")
            feature.faces = [FaceRegion(box: UnitRect(x: 0.3, y: 0.25, width: 0.25, height: 0.3), captureQuality: 0.8)]
            features[record.assetID] = feature
        }
        let direction = Direction(brief: "A candid and its supporting detail", style: .baseline,
                                  coverAssetID: cover.assetID, orderedAssetIDs: [cover.assetID, lead.assetID, detail.assetID],
                                  moments: [.init(label: "opening", photos: [cover.assetID], mustInclude: [cover.assetID], size: "1"),
                                            .init(label: "together", photos: [lead.assetID, detail.assetID],
                                                  mustInclude: [lead.assetID, detail.assetID], size: "few")],
                                  coverCandidates: [cover.assetID])
        for keepOrder in [false, true] {
            let context = CompositionContext(aspect: .portrait4x5, photos: records, features: features,
                                             triage: [:], flagged: [], sequenceIntent: [:], stylePack: try StylePackLoader.load(),
                                             maxSlides: 2, exactSet: true, keepOrder: keepOrder, pages: [coverPage, body])
            let result = try #require(PageSearch.search(direction, id: "c1", family: "A", pages: context.pages,
                                                        context: context, seed: 17))
            let resolved = LayoutResolver.resolve(result.plan, context: LayoutContext(aspect: context.aspect,
                photos: records, features: features, stylePack: context.stylePack, seed: 17, pages: context.pages, keepOrder: keepOrder))
            let leadElement = try #require(resolved.slides.flatMap(\.elements).first { $0.assetID == lead.assetID })
            #expect(leadElement.frame.width > 0.7)
            #expect(result.whiteCards == 0)
            #expect(Set(result.plan.photoAssetIDs) == Set(records.keys))
            #expect(resolved.slides.flatMap(\.elements).filter { $0.kind == .photo }.allSatisfy {
                ($0.crop?.width ?? 1) * ($0.crop?.height ?? 1) >= SlotAssignment.cropFloor
            })
        }
    }

    @Test func widePhotoSelectionPrefersACompositionWithLessCropLoss() throws {
        let cover = photo("cover", aspect: 0.75)
        let wide = photo("wide", aspect: 1.35)
        let coverPage = page("cover-page", slotAspect: 0.75, frame: UnitRect(x: 0.1, y: 0.07, width: 0.8, height: 0.8 * 0.8 / 0.75), cover: true)
        let distractors = (0..<12).map { index in
            page(String(format: "a-distractor-%02d", index), slotAspect: 1.95,
                 frame: UnitRect(x: 0.1, y: 0.25, width: 0.8, height: 0.8 * 0.8 / 1.95))
        }
        let bestWidePage = page("z-wide-fit", slotAspect: 1.35,
                                frame: UnitRect(x: 0.05, y: 0.2, width: 0.9, height: 0.9 * 0.8 / 1.35))
        let pages = [coverPage] + distractors + [bestWidePage]
        let context = CompositionContext(
            aspect: .portrait4x5,
            photos: [cover, wide].reduce(into: [:]) { $0[$1.assetID] = $1 },
            features: [:], triage: [:], flagged: [], sequenceIntent: [:],
            stylePack: try StylePackLoader.load(), maxSlides: nil, exactSet: true,
            keepOrder: false, pages: pages
        )
        let direction = Direction(
            brief: "wide candid moment", style: .baseline, coverAssetID: cover.assetID,
            orderedAssetIDs: [],
            moments: [
                .init(label: "cover", photos: [cover.assetID], mustInclude: [cover.assetID], size: "1"),
                .init(label: "wide moment", photos: [wide.assetID], mustInclude: [wide.assetID], size: "1")
            ],
            coverCandidates: [cover.assetID]
        )

        let result = try #require(PageSearch.search(direction, id: "wide-fit", family: "A", pages: pages,
                                                    context: context, seed: 12))
        let body = try #require(result.plan.slides.last)
        let resolved = LayoutResolver.resolve(result.plan, context: LayoutContext(
            aspect: context.aspect, photos: context.photos, features: context.features,
            stylePack: context.stylePack, seed: 12, storyHint: context.storyHint,
            pages: context.pages, keepOrder: context.keepOrder
        ))
        let wideElement = try #require(resolved.slides.last?.elements.first { $0.assetID == wide.assetID })

        #expect(body.placement?.pageID == bestWidePage.id)
        #expect(wideElement.frame.width / wideElement.frame.height > 1.5)
        #expect((wideElement.crop?.width ?? 0) * (wideElement.crop?.height ?? 0) > 0.98)
        #expect(result.whiteCards == 0)

        // Exercise the actual painter and persisted editable document, not only search metadata.
        let tmp = try TempDirectory(); defer { tmp.remove() }
        let source = try tmp.sub("photos")
        for record in [cover, wide] {
            try FixtureFactory.writeJPEG(to: source.appending(path: record.sourceRelativePaths[0]),
                                         width: record.pixelWidth, height: record.pixelHeight)
        }
        let document = CanvasDocument(from: resolved, photos: context.photos)
        let reopened = try JSONDecoder().decode(CanvasDocument.self, from: JSONEncoder().encode(document))
        let preview = try DocumentRenderer().render(document, photos: context.photos, sourceFolder: source,
                                                    outputDirectory: tmp.sub("preview"))
        let exported = try DocumentRenderer().render(reopened, photos: context.photos, sourceFolder: source,
                                                     outputDirectory: tmp.sub("export"))
        #expect(preview.failures.isEmpty && exported.failures.isEmpty)
        #expect(preview.names.count == 2 && exported.names == preview.names)
        for name in preview.names {
            let previewURL = tmp.url.appending(path: "preview/\(name)")
            let exportURL = tmp.url.appending(path: "export/\(name)")
            #expect(try Data(contentsOf: previewURL) == Data(contentsOf: exportURL))
            let imageSource = try #require(CGImageSourceCreateWithURL(exportURL as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
            #expect(image.width == 1080 && image.height == 1350)
        }
    }

    private func page(_ id: String, slotAspect: Double, frame: UnitRect, cover: Bool = false) -> DesignedSet {
        DesignedSet(id: id, sourceRef: "layout-refinement", aspect: .portrait4x5, slideCount: 1,
                    background: "#FFFFFF", slots: [.init(frame: frame, aspect: slotAspect, z: 0,
                                                         crossesSeam: false, roleHint: "hero")],
                    family: "A", sourceTemplate: id, pageIndex: 0,
                    pageRole: cover ? "cover" : "statement", coverCapable: cover)
    }

    /// Wide photos never float on white: a lone landscape bridges two slides or sits on a large card
    /// matted in its own tone, and a slide never mixes moments.
    @Test(arguments: ["3", "5", "7", "9"])
    func wideMomentsBridgeStackAndMatInsteadOfFloatingOnWhite(family: String) throws {
        let library = try StylePackLoader.loadDesignedPages()
        let portraits = (0..<3).map { photo("p\($0)", aspect: 3.0 / 4) }
        let wides = ["hill", "tea-a", "tea-b", "lunch"].map { photo($0, aspect: 4.0 / 3) }
        let records = portraits + wides
        var features: [AssetID: PhotoFeatures] = [:]
        for record in records { features[record.assetID] = PhotoFeatures(assetID: record.assetID, analyzerVersion: "fixture") }
        let ctx = CompositionContext(aspect: .portrait4x5,
            photos: Dictionary(uniqueKeysWithValues: records.map { ($0.assetID, $0) }), features: features,
            triage: [:], flagged: [], sequenceIntent: [:], stylePack: try StylePackLoader.load(), maxSlides: nil,
            exactSet: true, pages: library.sets)
        let id = { AssetID(rawValue: $0) }
        let moments: [Direction.Moment] = [
            .init(label: "arrival", photos: [id("p0")], mustInclude: [id("p0")], size: "1"),
            .init(label: "view", photos: [id("hill")], mustInclude: [id("hill")], size: "1"),
            .init(label: "tea", photos: [id("tea-a"), id("tea-b")], mustInclude: [id("tea-a"), id("tea-b")], size: "few"),
            .init(label: "lunch", photos: [id("lunch"), id("p1"), id("p2")], mustInclude: [id("lunch"), id("p1"), id("p2")], size: "few"),
        ]
        let direction = Direction(brief: "A day out", style: .baseline, coverAssetID: id("p0"),
                                  orderedAssetIDs: moments.flatMap(\.photos), moments: moments, coverCandidates: [id("p0")])
        let result = try #require(PageSearch.search(direction, id: "c1", family: family, pages: library.sets, context: ctx, seed: 3))
        #expect(result.whiteCards == 0)
        #expect(Set(result.plan.photoAssetIDs) == Set(records.map(\.assetID)))
        let momentOf = Dictionary(uniqueKeysWithValues: moments.enumerated().flatMap { index, moment in moment.photos.map { ($0, index) } })
        for slide in result.plan.slides {
            let resolved = try #require(slide.placement?.slide)
            let photos = resolved.elements.filter { $0.kind == .photo && $0.assetID != nil }
            let coverage = resolved.metrics?.coverage ?? 1
            if photos.count == 1, coverage < Ground.cardCoverage {
                #expect(Ground.isToned(resolved.background), "a lone card sits on the option's ground")
            }
            #expect(!(photos.count == 1 && Ground.isBlank(resolved.background) && coverage < TasteCritic.Weights.blankCoverage))
            #expect(Set(photos.compactMap { $0.assetID.flatMap { momentOf[$0] } }).count <= 1, "one slide, one moment")
        }
        let grounds = Set(result.plan.slides.compactMap { $0.placement?.slide?.background }.filter { Ground.isToned($0) })
        #expect(grounds.count <= 1, "one ground for the whole option")
        let pages = result.plan.slides.compactMap(\.placement?.pageID)
        #expect(pages.contains { $0.hasPrefix("ak14-house-bridge") }, "a lone wide photo bridges two slides")
        #expect(TasteCritic.review(result.plan, context: ctx).findings.filter { $0.kind == .deadSpace }.isEmpty)

        // Paper is the house ground; a set of dim photos takes the dark mat instead.
        #expect(grounds.allSatisfy { $0 == "paper" })
        for record in records { features[record.assetID]?.meanLuminance = 0.2 }
        let dimContext = CompositionContext(aspect: .portrait4x5,
            photos: Dictionary(uniqueKeysWithValues: records.map { ($0.assetID, $0) }), features: features,
            triage: [:], flagged: [], sequenceIntent: [:], stylePack: try StylePackLoader.load(), maxSlides: nil,
            exactSet: true, pages: library.sets)
        let dim = try #require(PageSearch.search(direction, id: "c1", family: family, pages: library.sets, context: dimContext, seed: 3))
        let dimGrounds = Set(dim.plan.slides.compactMap { $0.placement?.slide?.background }.filter { Ground.isToned($0) })
        #expect(!dimGrounds.isEmpty && dimGrounds.allSatisfy { $0.hasPrefix("tone:") && $0.hasSuffix(":deep") })
    }

    /// A tilted open horizon is levelled in the finished option; a hillside, which Vision also
    /// reports as a tilted horizon, is left alone, and so is a document saved before the field existed.
    @Test func openHorizonIsLevelledAndHillsidesAreLeftAlone() throws {
        let library = try StylePackLoader.loadDesignedPages()
        let records = ["sea", "slope", "plain"].map { photo($0, aspect: 3.0 / 4) }
        var features: [AssetID: PhotoFeatures] = [:]
        for record in records {
            var f = PhotoFeatures(assetID: record.assetID, analyzerVersion: "fixture")
            if record.assetID.rawValue != "plain" { f.horizonDegrees = 3 }
            f.labels = [SceneLabel(identifier: "sky", confidence: 0.9)]
                + (record.assetID.rawValue == "slope" ? [SceneLabel(identifier: "grass", confidence: 0.6)] : [])
            features[record.assetID] = f
        }
        let ctx = CompositionContext(aspect: .portrait4x5,
            photos: Dictionary(uniqueKeysWithValues: records.map { ($0.assetID, $0) }), features: features,
            triage: [:], flagged: [], sequenceIntent: [:], stylePack: try StylePackLoader.load(), maxSlides: nil,
            exactSet: true, pages: library.sets)
        let moments = records.map { Direction.Moment(label: $0.assetID.rawValue, photos: [$0.assetID], mustInclude: [$0.assetID], size: "1") }
        let direction = Direction(brief: "A day out", style: .baseline, coverAssetID: records[0].assetID,
                                  orderedAssetIDs: records.map(\.assetID), moments: moments, coverCandidates: [records[0].assetID])
        let result = try #require(PageSearch.search(direction, id: "c1", family: "3", pages: library.sets, context: ctx, seed: 3))
        var turned: [String: Double] = [:]
        for slide in result.plan.slides {
            for element in slide.placement?.slide?.elements ?? [] where element.kind == .photo {
                if let id = element.assetID { turned[id.rawValue] = element.adjustments?.straighten ?? 0 }
            }
        }
        #expect(turned == ["sea": -3, "slope": 0, "plain": 0])
        let old = try JSONDecoder().decode(PhotoAdjustments.self, from: Data(#"{"exposure":0.2}"#.utf8))
        #expect(old.exposure == 0.2 && old.straighten == 0)
    }

    /// A small family group in the middle of a wide sea shot, with someone standing apart at the
    /// left edge, fills an edge-to-edge slide by cropping to the group (the owner said the floated
    /// version "needed zoom"). The bystander may leave the frame whole, never cut in half.
    @Test func wideGroupShotZoomsToTheGroupAndDropsABystanderWhole() throws {
        let library = try StylePackLoader.loadDesignedPages()
        let record = photo("beach", aspect: 4.0 / 3)
        var f = PhotoFeatures(assetID: record.assetID, analyzerVersion: "fixture")
        f.faces = [0.038, 0.413, 0.458].map { FaceRegion(box: UnitRect(x: $0, y: 0.47, width: 0.026, height: 0.035), captureQuality: 0.2) }
        f.humans = [0.001, 0.384, 0.446, 0.523, 0.589].map { UnitRect(x: $0, y: 0.45, width: 0.07, height: 0.17) }
        f.salientRegions = [UnitRect(x: 0.26, y: 0.25, width: 0.71, height: 0.45)]
        let ctx = CompositionContext(aspect: .portrait4x5, photos: [record.assetID: record], features: [record.assetID: f],
            triage: [:], flagged: [], sequenceIntent: [:], stylePack: try StylePackLoader.load(), maxSlides: nil,
            exactSet: true, pages: library.sets)
        #expect(PageSearch.fillsEdge(record.assetID, context: ctx))
        let group = try #require(CropPlanner.mainGroup(f))
        #expect(group.lowerBound > 0.3 && group.upperBound < 0.7)
        #expect(CropPlanner.facesFit(f, crop: UnitRect(x: 0.25, y: 0, width: 0.6, height: 1)))
        #expect(!CropPlanner.facesFit(f, crop: UnitRect(x: 0.05, y: 0, width: 0.6, height: 1)))
    }

    @Test func groundToneTakesThePhotosHueAndStaysDark() throws {
        func solid(_ r: Double, _ g: Double, _ b: Double) throws -> CGImage {
            let ctx = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            return try #require(ctx.makeImage())
        }
        let green = try #require(GroundTone.color(of: solid(0.25, 0.6, 0.2), deep: true).components)
        #expect(green[1] > green[0] && green[1] > green[2] && green[1] < 0.25, "a deep green mat for a green hillside")
        let mist = try #require(GroundTone.color(of: solid(0.7, 0.7, 0.72), deep: true).components)
        #expect(abs(mist[0] - mist[2]) < 0.03 && mist[0] < 0.2, "grey photos get charcoal, not a tinted colour")
        let pale = try #require(GroundTone.color(of: solid(0.25, 0.6, 0.2), deep: false).components)
        #expect(pale.prefix(3).allSatisfy { $0 > 0.75 }, "airy options get a pale tint")
        #expect(GroundTone.parse("tone:a_1:light")?.deep == false && GroundTone.parse("#FFFFFF") == nil)
    }

    private func photo(_ id: String, aspect: Double) -> PhotoRecord {
        PhotoRecord(assetID: AssetID(rawValue: id), contentSHA256: id,
                    sourceRelativePaths: ["\(id).jpg"], byteCount: 1, fileType: "public.jpeg",
                    pixelWidth: Int((aspect * 1000).rounded()), pixelHeight: 1000,
                    exifOrientation: 1, metadata: CaptureMetadata(localDateTime: "2026:05:29 10:00:00"))
    }
}
