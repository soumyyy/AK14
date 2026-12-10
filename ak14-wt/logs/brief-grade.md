You are working in /Users/soumya/Developer/AK14 (Swift 6 SwiftPM). Other agents are editing Sources/iOSApp/Editor/*, Sources/Director/*, Sources/iOSApp/StoryPipeline.swift and backend/worker at the same time; do not touch those. You may ONLY edit:
- Sources/Core/Compose/CarouselGrade.swift (new)
- Sources/Core/Layout/LayoutResolver.swift (apply the grade to resolved photo elements)
- Sources/Render/CarouselRenderer.swift (the legacy photo path must apply the same adjustments as the document path)
- Sources/Render/DocumentRenderer.swift (only if its `adjust` function needs a fix, or to share the helper)
- Tests/CLITests/GradeE2ETests.swift (new)
Do not commit. Do not run git stash/reset/checkout.

## Goal: a subtle carousel-wide grade ("photo looks", spec CS-8)
Adjacent slides should feel like one edit: similar brightness and white balance, with nothing garish. This is a correction toward the set's own centre. It is NOT a filter.

## Spec
1. New `public enum CarouselGrade` in Core with
   `static func adjustments(for ids: [AssetID], features: [AssetID: PhotoFeatures]) -> [AssetID: PhotoAdjustments]`.
   - It uses `PhotoFeatures.color` (`ColorProfile`: `l` 0...100, `warmth` −1...1, `saturation` 0...1). Photos without a `color` get no adjustment.
   - Target = the median of the set's `l`, `warmth` and `saturation`.
   - Per photo, pull 40% of the way toward the target:
     - exposure EV = clamp(0.4 * (targetL − l) / 25, −0.35, +0.35)
     - warmth = clamp(0.4 * (targetWarmth − warmth) * 2, −0.25, +0.25), in the unit that `DocumentRenderer.adjust` uses (warmth * 1000 K)
     - saturation = clamp(0.4 * (targetSat − sat) * 1.5, −0.15, +0.15)
   - A deviation smaller than a dead-zone (|ΔL| < 4, |Δwarmth| < 0.03, |Δsat| < 0.04) gives 0 for that channel.
   - With fewer than 3 coloured photos, return an empty result.
   - Deterministic and pure.
2. Apply the grade in `LayoutResolver.resolve` for non-baseline plans only (the photos-only baseline stays untouched as the control). Compute it once per carousel over all photo IDs in the plan, then set `ResolvedElement.adjustments` on each photo element. If an element already has adjustments, add the grade to the existing values; never overwrite them.
   Add `public static var gradeEnabled = true` on `CarouselGrade`, so the owner can switch the grade off.
3. Legacy renderer parity: `CarouselRenderer.renderSlide` currently applies only `exposure`. Make it apply exposure, contrast, saturation and warmth with exactly the same filters, in the same order, as `DocumentRenderer.adjust`. Ideally both call one shared internal helper in Render, so preview and export can never diverge. Keep the software CIContext, so output stays deterministic.
4. Tests (`Tests/CLITests/GradeE2ETests.swift`; follow the style of the existing tests in Tests/CLITests, which build fixtures with `FixtureFactory` and run the real pipeline where needed):
   - The pure function: an outlier-bright photo gets negative exposure within the clamp; photos inside the dead-zone get zero; fewer than 3 photos gives an empty result.
   - The resolver: the baseline plan has no adjustments; a non-baseline plan's photo elements carry the grade.
   - Parity: the existing `DocumentE2ETests` still pass (legacy vs document byte identity for bridge conversions).
5. Run `swift test` (all must pass; there are currently 107) and report.

Implement now. Do not ask for confirmation; you are running non-interactively. End with a short report of the changes and the test results.
