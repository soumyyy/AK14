import Foundation

/// Whether two photos read as one scene when they share a slide. Owners rejected every slide that
/// joined two events (a wedding stage with a lunch hall, an arcade with a banquet) and accepted
/// pairs from one setting even a day apart (two tea-hill shots). Capture time and feature-print
/// distance could not tell those apart; the setting can. This reads Vision's scene labels as a
/// setting, and treats a missing setting as unknown, never as a match.
public enum SceneKinship {
    public enum Setting: String, CaseIterable, Sendable {
        case nature, sky, water, dining, ceremony, interior, street, ride
    }

    static let words: [Setting: Set<String>] = [
        .nature: ["land", "hill", "agriculture", "farm", "plant", "shrub", "foliage", "grass", "tree", "forest", "jungle",
                  "vegetation", "mountain", "rocks", "branch", "wood_natural", "path", "decorative_plant", "palm_tree"],
        .sky: ["sky", "blue_sky", "cloudy", "haze", "sunset_sunrise", "night_sky"],
        .water: ["water", "water_body", "ocean", "lake", "liquid", "beach", "shore", "river", "waterfall", "sea"],
        .dining: ["table", "tableware", "utensil", "plate", "cup", "spoon", "food", "drinking_glass", "restaurant", "bottle"],
        .ceremony: ["sari", "curtain", "gown", "chandelier", "wedding", "bride", "groom", "ceremony", "balloon", "bridal"],
        .interior: ["interior_room", "interior_shop", "furniture", "seat", "chair", "stairs", "airport"],
        .street: ["road", "road_other", "automobile", "car", "vehicle", "conveyance", "brick", "fence"],
        .ride: ["machine", "aircraft", "airplane", "amusement_park", "carousel", "roller_coaster"],
    ]
    /// Settings that mark an occasion: a photo that has one does not sit with a photo that lacks it.
    static let occasions: Set<Setting> = [.dining, .ceremony, .ride, .water]
    static let confidence = 0.4
    /// Two frames this close in time are one scene whatever the labels say.
    static let burst: TimeInterval = 20 * 60

    public static func settings(_ features: PhotoFeatures?) -> Set<Setting> {
        var result: Set<Setting> = []
        for label in features?.labels ?? [] where label.confidence >= confidence {
            let name = label.identifier.lowercased()
            for (setting, names) in words where names.contains(name) { result.insert(setting) }
        }
        return result
    }

    public static func kin(_ a: AssetID, _ b: AssetID, features: [AssetID: PhotoFeatures],
                           photos: [AssetID: PhotoRecord]) -> Bool {
        if let ta = photos[a]?.metadata.capturedAt, let tb = photos[b]?.metadata.capturedAt,
           abs(ta.timeIntervalSince(tb)) <= burst { return true }
        // Photos that were never labelled give no evidence either way.
        if (features[a]?.labels.isEmpty ?? true) && (features[b]?.labels.isEmpty ?? true) { return true }
        let sa = settings(features[a]), sb = settings(features[b])
        guard !sa.isDisjoint(with: sb) else { return false }
        return sa.intersection(occasions) == sb.intersection(occasions)
    }

    /// Pairs on one slide that do not belong together.
    public static func strangers(_ ids: [AssetID], features: [AssetID: PhotoFeatures],
                                 photos: [AssetID: PhotoRecord]) -> Int {
        var count = 0
        for i in ids.indices { for j in ids.indices where j > i {
            if !kin(ids[i], ids[j], features: features, photos: photos) { count += 1 }
        } }
        return count
    }
}
