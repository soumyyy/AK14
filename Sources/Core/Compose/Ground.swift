import Foundation

/// The ground under a lone photo. Owner ratings rejected small photos floating on white or cream
/// and accepted bordered cards; a card matted in its own photo's colour is the bordered version.
public enum Ground {
    /// A single photo below this share of its slide is a card, and a card needs a ground.
    public static let cardCoverage = 0.7

    /// `tone:<asset>:<deep|light>` is drawn by the renderers from the photo itself.
    public static func tone(_ asset: AssetID, deep: Bool) -> String {
        "tone:\(asset.rawValue):\(deep ? "deep" : "light")"
    }

    /// Grounds chosen for the photo (its own tone, or a blurred wash of it).
    public static func isToned(_ background: String) -> Bool {
        background.hasPrefix("tone:") || background.hasPrefix("wash:") || background == "paper"
    }

    /// Light, near-neutral page colours that read as leftover space around a lone photo.
    public static func isBlank(_ background: String) -> Bool {
        if ["white", "plain"].contains(background) { return true }
        let hex = background.hasPrefix("#") ? String(background.dropFirst()) : background
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return false }
        let r = Double((value >> 16) & 255) / 255, g = Double((value >> 8) & 255) / 255, b = Double(value & 255) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.85 && max(r, g, b) - min(r, g, b) < 0.12
    }
}
