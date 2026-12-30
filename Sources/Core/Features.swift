import Foundation

/// Normalized rectangle with a TOP-LEFT origin (converted from Vision's bottom-left origin).
public struct UnitRect: Codable, Sendable, Equatable {
    public let x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public struct FaceRegion: Codable, Sendable, Equatable {
    public let box: UnitRect
    public let captureQuality: Double?
    public init(box: UnitRect, captureQuality: Double?) { self.box = box; self.captureQuality = captureQuality }
}

/// Main person's recognized body joints in normalized, top-left-origin image coordinates.
public struct PoseJoints: Codable, Sendable, Equatable {
    public let neck: UnitPoint?
    public let hip: UnitPoint?
    public let leftShoulder: UnitPoint?
    public let rightShoulder: UnitPoint?
    public let leftElbow: UnitPoint?
    public let rightElbow: UnitPoint?
    public let leftWrist: UnitPoint?
    public let rightWrist: UnitPoint?

    public init(neck: UnitPoint?, hip: UnitPoint?, leftShoulder: UnitPoint?, rightShoulder: UnitPoint?,
                leftElbow: UnitPoint?, rightElbow: UnitPoint?, leftWrist: UnitPoint?, rightWrist: UnitPoint?) {
        self.neck = neck; self.hip = hip
        self.leftShoulder = leftShoulder; self.rightShoulder = rightShoulder
        self.leftElbow = leftElbow; self.rightElbow = rightElbow
        self.leftWrist = leftWrist; self.rightWrist = rightWrist
    }
}

/// Normalized point with a TOP-LEFT origin.
public struct UnitPoint: Codable, Sendable, Equatable {
    public let x: Double, y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct SceneLabel: Codable, Sendable, Equatable {
    public let identifier: String
    public let confidence: Double
    public init(identifier: String, confidence: Double) { self.identifier = identifier; self.confidence = confidence }
}

public enum FeatureName: String, Codable, Sendable, CaseIterable {
    case image, featurePrint, aesthetics, faces, humans, pose, saliency, classification, luminance, text
}

/// Colour character of a photo, from a 32×32 sRGB downsample (used to group photos that look good together).
public struct ColorProfile: Codable, Sendable, Equatable {
    /// Mean colour in CIELAB (L 0...100, a/b roughly −100...100).
    public var l: Double, a: Double, b: Double
    /// Mean HSV saturation, 0...1.
    public var saturation: Double
    /// Mean (red − blue), −1...1: positive is warm, negative is cool.
    public var warmth: Double
    /// Standard deviation of luma, 0...~0.5.
    public var contrast: Double
    public init(l: Double, a: Double, b: Double, saturation: Double, warmth: Double, contrast: Double) {
        self.l = l; self.a = a; self.b = b; self.saturation = saturation; self.warmth = warmth; self.contrast = contrast
    }
}

public struct PhotoFeatures: Codable, Sendable, Equatable {
    public let assetID: AssetID
    public let analyzerVersion: String
    public var aestheticScore: Double?
    public var isUtility: Bool?
    public var faces: [FaceRegion] = []
    public var humans: [UnitRect] = []
    /// Recognized joints for the person with the largest bounding area of found joints.
    public var pose: PoseJoints?
    public var salientRegions: [UnitRect] = []
    /// Confidence >= 0.3, at most 10, sorted by confidence descending.
    public var labels: [SceneLabel] = []
    /// Lines of readable text, and the share of the picture they take up.
    public var textLines: Int?, textArea: Double?
    /// How light the picture is, 0…1, on an 8×8 grid from the top left, so words over it can be told from it.
    public var tones: [Double]?
    public var meanLuminance: Double?
    /// Fraction of pixels with luma < 0.06.
    public var darkFraction: Double?
    /// Laplacian variance on a 256 px gray downsample, /1000, clamped 0...1. Low = blurry.
    public var sharpness: Double?
    public var color: ColorProfile?
    /// Tilt of the horizon Vision found, in degrees; positive means the picture leans clockwise. Nil when none was found.
    public var horizonDegrees: Double?
    /// Path relative to the cache root.
    public var featurePrintFile: String?
    /// FeatureName.rawValue -> error description. Empty means complete.
    public var failures: [String: String] = [:]

    public init(assetID: AssetID, analyzerVersion: String) {
        self.assetID = assetID; self.analyzerVersion = analyzerVersion
    }
}
