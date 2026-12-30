import Foundation

/// What the editor's sticker sheet offers.
public enum StickerLibrary {
    /// Drawn stickers, by art name.
    public static let drawn = ["smiley", "daisy", "sun", "cloud", "butterfly", "cherry", "leaf", "bolt", "heart", "star", "sparkle",
                               "burst", "arrow", "underline", "ring", "washi-stripe", "washi-dots", "washi-check", "clip", "pushpin", "pin"]

    /// A drawn sticker in the middle of a slide.
    public static func layer(_ name: String, id: String, slide: Int, in document: CanvasDocument) -> DocumentLayer {
        let count = Double(max(1, document.slideCount)), shape = Double(document.aspect.exportWidth) / Double(document.aspect.exportHeight)
        let (w, h): (Double, Double) = name.hasPrefix("washi") ? (0.24, 0.06) : name == "underline" ? (0.4, 0.09) : name == "clip" ? (0.06, 0.15) : name == "pin" ? (0.09, 0.13) : (0.2, 0.2)
        return DocumentLayer(id: id, kind: .sticker, frame: UnitRect(x: (Double(slide) + 0.5 - w / 2) / count, y: 0.5 - h * shape / 2, width: w / count, height: h * shape),
                             z: (document.layers.map(\.z).max() ?? 0) + 1, slideHint: slide, assetID: AssetID(rawValue: "art-\(name)"))
    }

    /// True when a photo has someone who can be lifted out of it.
    public static func canLift(_ photo: PhotoRecord, features: PhotoFeatures?) -> Bool { Board.stickerBody(stylePhoto(photo, features)) != nil }

    /// Someone lifted out of the user's own photo, in the middle of a slide.
    public static func layer(lifting photo: PhotoRecord, features: PhotoFeatures?, id: String, slide: Int, in document: CanvasDocument) -> DocumentLayer? {
        Board.stickerLayer(stylePhoto(photo, features), id: id, slide: slide, in: document, z: (document.layers.map(\.z).max() ?? 0) + 1)
    }

    private static func stylePhoto(_ p: PhotoRecord, _ f: PhotoFeatures?) -> StylePhoto {
        StylePhoto(id: p.assetID, aspect: Double(p.pixelWidth) / Double(max(1, p.pixelHeight)), pixelWidth: p.pixelWidth, pixelHeight: p.pixelHeight,
                   features: f, strength: 0, kind: .people, local: nil, town: nil, day: nil)
    }
}
