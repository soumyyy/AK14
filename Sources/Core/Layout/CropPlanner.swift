import Foundation

/// Chooses source crops so faces (then salient subjects) stay in frame.
public enum CropPlanner {
    /// People large enough to matter in the frame (small background figures are ignored).
    static func significantPeople(_ f: PhotoFeatures?) -> [UnitRect] {
        (f?.humans ?? []).filter { $0.height >= 0.2 }
    }

    /// True when a vertical cut at photo x runs through someone: inside a body, or within a
    /// face's width of a face (the shoulders and hair beside it).
    public static func cutsPerson(atX x: Double, _ f: PhotoFeatures?) -> Bool {
        guard let f else { return false }
        if f.faces.contains(where: { x > $0.box.x - $0.box.width && x < $0.box.x + 2 * $0.box.width }) { return true }
        return f.humans.contains { $0.height >= 0.1 && x > $0.x + 0.1 * $0.width && x < $0.x + 0.9 * $0.width }
    }

    /// Faces union if any, else the largest salient region, else nil (centre). With faces, the horizontal extent
    /// also covers significant people so group shots are centred on everyone, not just their faces.
    /// The horizontal span of the people a photo is about: faces and bodies grouped by the gaps
    /// between them, keeping the group with the most faces. Someone standing well apart, such as
    /// a passer-by at the edge of a beach shot, falls outside it. Nil without faces.
    public static func mainGroup(_ f: PhotoFeatures?) -> ClosedRange<Double>? {
        guard let f, let largest = f.faces.max(by: { $0.box.height < $1.box.height }) else { return nil }
        let items = (f.faces.map(\.box) + f.humans.filter { $0.height >= 0.1 }).sorted { $0.x < $1.x }
        let widths = items.map(\.width).sorted()
        let gap = max(0.05, 1.5 * widths[widths.count / 2])
        var groups: [ClosedRange<Double>] = []
        for item in items {
            if let last = groups.last, item.x <= last.upperBound + gap {
                groups[groups.count - 1] = last.lowerBound...max(last.upperBound, item.x + item.width)
            } else { groups.append(item.x...(item.x + item.width)) }
        }
        // The group with the most faces; the largest face breaks a tie.
        func faces(_ g: ClosedRange<Double>) -> Int { f.faces.filter { g.contains($0.box.x + $0.box.width / 2) }.count }
        let centre = largest.box.x + largest.box.width / 2
        let ranked = groups.sorted { (faces($0), $0.contains(centre) ? 1 : 0) > (faces($1), $1.contains(centre) ? 1 : 0) }
        // Only a clear majority makes the others bystanders: two people at opposite edges are a pair.
        if ranked.count > 1, faces(ranked[0]) <= faces(ranked[1]) {
            return ranked.map(\.lowerBound).min()!...ranked.map(\.upperBound).max()!
        }
        return ranked.first
    }

    /// True when a box lies inside the main group's span.
    static func inGroup(_ box: UnitRect, _ group: ClosedRange<Double>?) -> Bool {
        guard let group else { return true }
        return box.x + box.width > group.lowerBound && box.x < group.upperBound
    }

    public static func focus(_ f: PhotoFeatures?) -> UnitRect? {
        let group = mainGroup(f)
        if let faces = f?.faces.map(\.box).filter({ inGroup($0, group) }), !faces.isEmpty {
            let people = significantPeople(f).filter { inGroup($0, group) }
            guard !people.isEmpty else { return union(faces) }
            let wide = union(faces + people), heads = union(faces)
            return UnitRect(x: wide.x, y: heads.y, width: wide.width, height: heads.height)
        }
        if let people = Optional(significantPeople(f)), !people.isEmpty { return union(people) }
        return f?.salientRegions.max { $0.width * $0.height < $1.width * $1.height }
    }

    /// Cover crop of an image with aspect `imageAspect` (w/h) into a box with aspect `boxAspect`,
    /// centred on the focus and clamped inside the image. Returns source-normalized coordinates.
    public static func cover(imageAspect: Double, boxAspect: Double, features: PhotoFeatures?,
                             cropIntent: String = "balanced", anchorIntent: String = "center") -> UnitRect {
        var cw = 1.0, ch = 1.0
        if imageAspect > boxAspect { cw = boxAspect / imageAspect } else { ch = imageAspect / boxAspect }
        let hasFaces = !(features?.faces.isEmpty ?? true)
        let f = focus(features)
        // Tight crops zoom in on the subject, but never so far that faces are cut.
        if cropIntent == "tight", let f {
            let zoom = min(1.3, max(1, min(cw / max(f.width * 1.4, 0.01), ch / max(f.height * 1.4, 0.01))))
            cw /= zoom; ch /= zoom
        }
        var fx = f.map { $0.x + $0.width / 2 } ?? 0.5
        var fy = f.map { $0.y + $0.height / 2 } ?? 0.5
        switch anchorIntent {
        case "top": fy -= 0.12
        case "bottom": fy += 0.12
        case "left": fx -= 0.12
        case "right": fx += 0.12
        default: break
        }
        var x = fx - cw / 2, y = fy - ch / 2
        if hasFaces, let f {
            // Anchor shifts and tight zoom must never push a face out when the faces can fit.
            if f.width <= cw { x = min(max(x, f.x + f.width - cw), f.x) }
            if f.height <= ch { y = min(max(y, f.y + f.height - ch), f.y) } else { y = f.y - ch * 0.05 }  // heads over chins
        }
        x = min(max(0, x), 1 - cw); y = min(max(0, y), 1 - ch)
        return UnitRect(x: x, y: y, width: cw, height: ch)
    }

    /// True when every face is fully inside the crop and no significant person is cut at the sides
    /// (at most 12% of their width) or loses their head / more than 40% of their height.
    public static func facesFit(_ f: PhotoFeatures?, crop: UnitRect) -> Bool {
        let group = mainGroup(f)
        // Someone standing apart from the group may leave the frame whole, never in part.
        func outside(_ b: UnitRect) -> Bool {
            !inGroup(b, group) && (b.x + b.width <= crop.x + 0.01 || b.x >= crop.x + crop.width - 0.01)
        }
        let facesIn = (f?.faces ?? []).allSatisfy {
            outside($0.box) || ($0.box.x >= crop.x - 0.01 && $0.box.y >= crop.y - 0.01 &&
            $0.box.x + $0.box.width <= crop.x + crop.width + 0.01 && $0.box.y + $0.box.height <= crop.y + crop.height + 0.01)
        }
        let peopleIn = significantPeople(f).allSatisfy { h in
            if outside(h) { return true }
            let cutLeft = max(0, crop.x - h.x), cutRight = max(0, (h.x + h.width) - (crop.x + crop.width))
            let visibleTop = max(h.y, crop.y), visibleBottom = min(h.y + h.height, crop.y + crop.height)
            return cutLeft <= 0.12 * h.width && cutRight <= 0.12 * h.width
                && h.y >= crop.y - 0.02 && (visibleBottom - visibleTop) >= 0.6 * h.height
        }
        return facesIn && peopleIn
    }

    /// The fraction of a salient region that remains inside a crop. The largest region is the
    /// subject proxy because small secondary saliency should not veto an otherwise safe cover.
    public static func salientRetention(_ f: PhotoFeatures?, crop: UnitRect) -> Double {
        guard let region = f?.salientRegions.max(by: { $0.width * $0.height < $1.width * $1.height }) else {
            return 1
        }
        let x0 = max(region.x, crop.x), y0 = max(region.y, crop.y)
        let x1 = min(region.x + region.width, crop.x + crop.width)
        let y1 = min(region.y + region.height, crop.y + crop.height)
        let intersection = max(0, x1 - x0) * max(0, y1 - y0)
        return intersection / max(region.width * region.height, 0.0001)
    }

    /// Shared clean-policy predicate for a single photo filling the carousel canvas.
    /// Retention is source-area retention, not the inverse of an aspect-ratio delta.
    public static func fullBleedEligible(imageAspect: Double, boxAspect: Double,
                                         features: PhotoFeatures?) -> Bool {
        let crop = cover(imageAspect: imageAspect, boxAspect: boxAspect, features: features)
        return facesFit(features, crop: crop) && salientRetention(features, crop: crop) >= 0.85
            && crop.width * crop.height >= SlotAssignment.cropFloor
    }

    /// Face boxes mapped into canvas pixels for a photo drawn with `crop` into `frame`.
    public static func facesOnCanvas(_ f: PhotoFeatures?, crop: UnitRect, frame: Box) -> [Box] {
        (f?.faces ?? []).compactMap { face in
            let b = face.box
            let x = (b.x - crop.x) / crop.width, y = (b.y - crop.y) / crop.height
            let box = Box(x: frame.x + x * frame.w, y: frame.y + y * frame.h,
                          w: b.width / crop.width * frame.w, h: b.height / crop.height * frame.h)
            let clipped = box.intersection(frame)
            return clipped.area > 0 ? clipped : nil
        }
    }

    static func union(_ rects: [UnitRect]) -> UnitRect {
        let x0 = rects.map(\.x).min()!, y0 = rects.map(\.y).min()!
        let x1 = rects.map { $0.x + $0.width }.max()!, y1 = rects.map { $0.y + $0.height }.max()!
        return UnitRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
}
