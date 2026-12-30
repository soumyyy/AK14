import Foundation

/// Tells photos somebody took from everything else that ends up in a camera roll, by what the file itself says.
///
/// A phone or a camera writes its model, and usually a place, into every picture. An image saved from a chat or
/// the web has neither, and the date on it is the day it was saved.
public enum PhotoSieve {
    /// Taken with a camera, as opposed to saved from a chat or the web.
    public static func isOwn(_ p: PhotoRecord) -> Bool { p.metadata.cameraModel != nil || p.metadata.hasLocation }

    /// A picture of something, as opposed to a screenshot, a form, a poster or a page of text.
    public static func isPicture(_ p: PhotoRecord, _ f: PhotoFeatures?) -> Bool {
        if p.metadata.isScreenshot || (p.fileType == "public.png" && !isOwn(p)) { return false }
        guard let f else { return true }
        if isMostlyWords(f) { return false }
        // People in front of a blackboard are a photo of people.
        if !f.faces.isEmpty || !f.humans.isEmpty { return true }
        if f.isUtility == true { return false }
        let paper = ["document", "screenshot", "receipt", "map", "chalkboard", "printed_page", "whiteboard", "handwriting"]
        return !f.labels.prefix(4).contains { paper.contains($0.identifier) }
    }
    /// A slogan on a shirt or a sign down the street is part of a photo. Paragraphs are not.
    static func isMostlyWords(_ f: PhotoFeatures) -> Bool { (f.textLines ?? 0) >= 6 || (f.textArea ?? 0) > 0.07 }

    /// The photos a carousel may be made from when the app does the choosing. Saved images only count when there is
    /// little else, and pages of text never do, unless there is nothing but them. A photo chosen by hand is always kept.
    public static func keep(_ photos: [PhotoRecord], features: [AssetID: PhotoFeatures], required: Set<AssetID> = []) -> [PhotoRecord] {
        let pictures = photos.filter { isPicture($0, features[$0.assetID]) }, own = pictures.filter(isOwn)
        let kept = Set((own.count >= max(6, pictures.count / 6) ? own : pictures.isEmpty ? photos : pictures).map(\.assetID))
        return photos.filter { kept.contains($0.assetID) || required.contains($0.assetID) }
    }
}
