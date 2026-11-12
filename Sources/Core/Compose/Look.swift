import Foundation

/// One edit for a whole option: the ground behind every photo that does not fill its slide, the
/// title's face, a shared grade and a finish. A carousel whose slides each pick their own colour
/// reads as a slideshow; one ground and one type voice across the swipe reads as a post.
public struct Look: Sendable, Equatable {
    /// A near-black mat in the cover's hue, or a pale paper tint of it.
    public var deep: Bool
    /// A serif display title, or small tracked capitals.
    public var serif: Bool
    public var grain: Double

    public static let ink = "#F2EFE8", dark = "#1A1A1A"

    /// Photos darker than this on the whole (night, stage light, interiors) glare against paper.
    public static let dimPhotos = 0.36

    /// Paper is the house ground. The dark mat is kept for options whose photos are dark
    /// themselves, where a pale page would outshine the pictures. Quiet, undecorated options
    /// speak in the serif; busier ones in capitals. Nothing here names a concept.
    public static func of(_ direction: Direction?, photos: [AssetID] = [], features: [AssetID: PhotoFeatures] = [:]) -> Look {
        let light = photos.compactMap { features[$0]?.meanLuminance }.sorted()
        let deep = !light.isEmpty && light[light.count / 2] < dimPhotos
        guard let style = direction?.style else { return Look(deep: deep, serif: true, grain: 0) }
        let busy = style.density == "dense" || style.grouping == "collage" || style.overlap == "bold"
        return Look(deep: deep, serif: !busy, grain: style.decoration == "none" ? 0 : 0.05)
    }

    /// Dresses a composed option. The baseline control is left exactly as composed.
    public static func finish(_ plan: inout CarouselPlan, context: LayoutContext) {
        guard !plan.isBaseline else { return }
        let placed = plan.slides.compactMap(\.placement?.slide)
        let photoIDs = placed.flatMap { $0.elements.filter { $0.kind == .photo }.compactMap(\.assetID) }
        guard let anchor = photoIDs.first else { return }
        let look = of(plan.direction, photos: photoIDs, features: context.features)
        let ground = look.deep ? Ground.tone(anchor, deep: true) : "paper"
        let grades = CarouselGrade.gradeEnabled ? CarouselGrade.adjustments(for: photoIDs, features: context.features) : [:]
        let height = Double(context.aspect.exportHeight)

        for index in plan.slides.indices {
            guard var slide = plan.slides[index].placement?.slide else { continue }
            // Dates scattered under photos are decoration, not information.
            slide.elements.removeAll { $0.kind == .text && $0.textRole == "caption" }
            let photos = slide.elements.filter { $0.kind == .photo && $0.assetID != nil }
            let open = TasteCritic.coverage(photos) < 0.985
            let ours = Ground.isBlank(slide.background) || Ground.isToned(slide.background)
            if open, ours {
                slide.background = ground
                // A print has square corners; rounded boxes read as app chrome.
                if photos.count == 1 {
                    for i in slide.elements.indices where slide.elements[i].kind == .photo { slide.elements[i].cornerRadius = nil }
                }
            }
            for i in slide.elements.indices {
                switch slide.elements[i].kind {
                case .photo:
                    guard let id = slide.elements[i].assetID else { break }
                    var edit = grades[id] ?? slide.elements[i].adjustments ?? PhotoAdjustments()
                    // A print that is already tilted on the page is not levelled as well.
                    if slide.elements[i].rotationDegrees == 0 { edit.straighten = Develop.straighten(context.features[id]) }
                    if !edit.isNeutral { slide.elements[i].adjustments = edit }
                case .text:
                    let frame = slide.elements[i].frame
                    let overPhoto = photos.contains { $0.frame.x < frame.x + frame.width && frame.x < $0.frame.x + $0.frame.width
                        && $0.frame.y < frame.y + frame.height && frame.y < $0.frame.y + $0.frame.height }
                    if !overPhoto, open, ours { slide.elements[i].textColor = look.deep ? ink : dark }
                    if slide.elements[i].textRole == "title", let text = slide.elements[i].text {
                        // Beside a lone photo the title takes the whole band, not the page's small slot.
                        if !overPhoto, photos.count == 1 {
                            let top = photos[0].frame.y, bottom = photos[0].frame.y + photos[0].frame.height
                            if frame.y < top, top >= 0.12 {
                                slide.elements[i].frame = UnitRect(x: 0.06, y: 0.035, width: 0.88, height: top - 0.06)
                            } else if frame.y >= bottom, 1 - bottom >= 0.12 {
                                slide.elements[i].frame = UnitRect(x: 0.06, y: bottom + 0.03, width: 0.88, height: 1 - bottom - 0.06)
                            }
                        }
                        look.set(text, on: &slide.elements[i], height: height, aspect: context.aspect)
                    }
                default: break
                }
            }
            slide.grain = look.grain
            plan.slides[index].placement?.slide = slide
        }
    }

    /// Sets the title large in the option's face. A small grey line is not a title.
    private func set(_ text: String, on element: inout ResolvedElement, height: Double, aspect: CarouselAspect) {
        let plain = text.lowercased() == text.uppercased() ? text : text.prefix(1).uppercased() + text.dropFirst().lowercased()
        let width = element.frame.width, lines = element.frame.height >= 0.13 ? 2 : 1
        if serif {
            let size = TemplateVocabulary.fitted(plain, fontSize: height * 0.088, width: width, style: 1, letterSpacing: 0,
                                                 lines: lines, height: height, aspect: aspect)
            element.text = plain
            element.fontID = "font-instrumentserif"; element.fontSize = size
            element.letterSpacing = 0; element.lineSpacing = -size * 0.06; element.numberOfLines = lines
        } else {
            let value = plain.uppercased()
            let base = height * 0.04
            let size = TemplateVocabulary.fitted(value, fontSize: base, width: width, style: 2, letterSpacing: base * 0.14,
                                                 lines: lines, height: height, aspect: aspect)
            element.text = value
            element.fontID = "font-inter"; element.fontSize = size
            element.letterSpacing = size * 0.14; element.lineSpacing = size * 0.25; element.numberOfLines = lines
        }
    }
}

/// Words fit for a cover. The model's poetic triads ("Mist, tea, together") were the one thing the
/// owner called cringey on an option they would otherwise post.
public enum TitleVoice {
    static let worn: Set<String> = ["together", "memories", "memory", "vibes", "moments", "forever", "journey", "adventure",
                                    "adventures", "magic", "magical", "wanderlust", "blessed", "unforgettable", "bliss"]

    public static func acceptable(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...32).contains(trimmed.count) else { return false }
        if trimmed.filter({ $0 == "," }).count >= 2 { return false }
        let words = trimmed.lowercased().split { !$0.isLetter }.map(String.init)
        return !words.contains(where: worn.contains)
    }

    /// The first usable title: the planner's ideas, then, only when it offered ideas and all
    /// were refused, the name it gave the cover's own moment. A planner that offers no title has
    /// said none is honest; a scene label ("Outdoor family photos") is not a title to print then.
    public static func choose(_ direction: Direction?, cover: AssetID?) -> String? {
        guard let direction else { return nil }
        let ideas = direction.titleIdeas + [direction.titleIdea].compactMap { $0 }
        if let idea = ideas.first(where: acceptable) { return idea }
        guard !ideas.isEmpty else { return nil }
        let own = direction.moments.first { moment in cover.map(moment.photos.contains) ?? false }?.label
        return ([own].compactMap { $0 } + direction.moments.map(\.label)).first(where: acceptable)
    }
}
