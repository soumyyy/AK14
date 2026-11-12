import Foundation

/// The small fixes a person makes to a photo before posting it. Camera orientation is already
/// applied when a photo is read; this levels a tilted horizon. Perspective is not corrected.
public enum Develop {
    /// Below this the tilt is not visible; above it the tilt is probably meant, or the line Vision
    /// found is not a horizon at all.
    public static let least = 0.8, most = 4.0
    /// Vision reads a hillside or a path as a horizon and "levels" the trees over. On the owner's
    /// 448 photos only an open horizon was dependable: plenty of sky or sea, and no ground that
    /// could slope.
    static let open: Set<String> = ["sky", "blue_sky", "ocean", "sea", "water_body", "lake"]
    static let sloping: Set<String> = ["land", "grass", "hill", "mountain", "rocks", "plant", "foliage", "tree", "forest",
                                       "agriculture", "farm", "structure", "road", "path", "sand", "beach"]
    /// Levelling zooms in by up to about a tenth, so a face at the border would be cut.
    static let faceMargin = 0.06

    /// Degrees to turn the picture clockwise, or 0 to leave it alone. Only pictures that plausibly
    /// have a horizon are levelled: outdoors, with no face near the border.
    public static func straighten(_ features: PhotoFeatures?) -> Double {
        guard let features, let tilt = features.horizonDegrees, (least...most).contains(abs(tilt)) else { return 0 }
        let seen = { (names: Set<String>, least: Double) in
            features.labels.contains { names.contains($0.identifier) && $0.confidence >= least }
        }
        guard seen(open, 0.8), !seen(sloping, 0.3) else { return 0 }
        let nearBorder = features.faces.contains { face in
            face.box.x < faceMargin || face.box.y < faceMargin
                || face.box.x + face.box.width > 1 - faceMargin || face.box.y + face.box.height > 1 - faceMargin
        }
        return nearBorder ? 0 : -tilt
    }
}
