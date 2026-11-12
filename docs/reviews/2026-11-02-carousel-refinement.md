# Carousel refinement verification

## Implemented behavior

- Burst alternate selection uses one balanced ranking pass per burst rather than technical quality alone. The regression explicitly establishes a different winner under the old technical ranking.
- Moment-based plans distinguish photo count from page count; legacy single-photo validation and exact-set requirements remain intact.
- Exact-set planner requests attach images for every required candidate. The transport regression now supplies a valid exact-set response and asserts successful planning and a complete spine.
- Page preselection uses memoized feasible assignments, including moment bounds, order, crop, face, and seam checks. It no longer ranks by coarse shape labels or number of feasible combinations.
- Body-page assignment gives the strongest story-ranked photo a soft lead preference. Required input order takes precedence.
- Six original landscape companions provide two single-photo geometries per family. They live separately from generated imports in `authored-pages.json` so reimporting cannot erase them. The lower variants are body pages, not covers. Family 7 retains its white background.
- Core Text fits complete titles against the actual font, line count, and render box. A live title that previously lost its final word now renders in full. Preview and export use the same fitted frame.
- The unslop pass gives adjustments larger touch targets, removes duplicate text controls, updates option thumbnails from edited previews, and moves rendering feedback into an overlay so the canvas does not resize. Dismissing adjustments commits the final slider value.
- Text-sheet presentation carries its layer identity. Returning to an edited option no longer opens the new-text sheet by mistake.

## Automated evidence

`swift test --jobs 2` passed 201 tests in eight suites on macOS (118.364 seconds). The run includes the full-title rendering regression and a modern fallback plan with a 15-slide request. Later interface edits are outside the Swift package and use the physical-device checks below.

Coverage includes bundled-catalogue wide group shots with faces at both edges, input-order preservation, lead-slot hierarchy, deterministic assignment, actual PNG rendering, JSON document replay, and byte-identical preview/export. The existing 60-photo regression passed on macOS; its historical test name mentions a simulator, but no simulator was used.

The privacy test previously matched decimal fragments in stage durations. It now inspects structured coordinate fields, excludes only the report's timing table from its text scan, and deliberately includes GPS-like timing values to reproduce the false-positive condition.

Signed builds for the paired physical iPhone pass, including the final delivery build. Both editor tests passed on the physical iPhone before the unslop pass. After unslop, text edits, undo, redo, and Save to Photos passed in `EditorUITests.testCanvasEditorAddEditUndoRedoAndSave` (39.489 seconds). The adjustment test exposed a dismiss-time commit edge case. After the fix, `EditorUITests.testAdjustPhotoWarmthIsUndoable` passes on the physical iPhone (25.093 seconds). Initial obstructed runs were rejected as evidence because a video-call window covered Undo and Redo.

The added `EditorUITests.testEditedOptionSurvivesSwitchingAndSave` exposed stale sheet state after returning to an option. After the item-based presentation fix, the test passes on the physical iPhone (33.398 seconds). It adds text, opens another option, returns, reads the original text through Edit, and saves to Photos. The final signed app is installed on the paired iPhone. Phone test result bundles remain under `/tmp/ak14-unslop-adjustment.xcresult` and `/tmp/ak14-unslop-switch-fixed.xcresult`.

## Real-photo artifacts

Three stored IMG runs were copied before recomposition; originals under `runs/` were not modified. Render artifacts and execution logs are under `.ak14-cache/refinement-jrebu60i/verified/` (ignored by git). Earlier inspection output is in the parent directory. Run IDs:

- `20260926-091442-547052`
- `20260926-091727-6a3c0b`
- `20260926-094318-6d87c2`

These three runs use stored model directions. Opus inspected a complete eight-slide option, additional covers and pair pages, and one historical output. The review found no face clipping in the inspected slides. The historical comparison spans earlier engine changes as well as this patch, so it does not isolate this patch's preference effect.

A fresh AI run is stored at `.ak14-cache/refinement-jrebu60i/live-runs/20261101-191537-0f4392/`. It processed 448 event photos, triaged 87 candidates, planned from 30, and returned `ok` without a planner repair. Its calls were occasion splitting, triage, and planning. The output contains three designed options and a baseline. The final renderer replay is also in `verified/20261101-191537-0f4392/`. Inspection of the title exposed the clipping regression and confirmed the fix. This is a successful live integration check, not a claim of measured owner preference.

## Independent review

Luna implemented selection and layout work. Opus reviewed both passes. The final review accepted the assignment cache, safety, order, exact-set behavior, and authored geometry. Its remaining fallback-count defect is fixed and covered by the 15-slide test. Parent follow-up fixes align tied lead-photo choices and strengthen coordinate-key checks. Visual feedback led to the second landscape geometry per family and the consistent family 7 background.

## Interface audit

The unslop pass used screenshots from the physical iPhone and the current SwiftUI source.

| Location | Observed issue | Correction |
| --- | --- | --- |
| `CanvasEditorView` adjustment sheet | Dense rows and a nested dark card made controls cramped. Done used low-contrast accent text. | Larger sheet and row targets, native material, and primary text on actions. |
| `CanvasEditorView` text controls | Font and Colour opened the same text editor as Edit. | One honest Edit action retains the working behavior. |
| `CanvasEditorView` preview status | A conditional progress row changed the canvas height during rendering. | A non-layout-changing status overlay. |
| `OptionsReviewStage` | Option thumbnails loaded the original cover after edits. The Share control was disproportionately tall. | Load the latest completed editor preview and use a regular-size Share control. |

Direct editing remains on the options screen. Dark surfaces, the green accent, undo, redo, and Save to Photos remain intact. Device screenshots use synthetic test photos; real output quality is assessed from the separate IMG renders.

## Remaining verification

The product still benefits from the owner's preference feedback across more occasions. The current evidence establishes concrete behavior and rendering improvements, not universal post-worthiness. Live AI planning was verified through the shared CLI pipeline; the phone tests use deterministic local generation. No simulator was used after the owner's prohibition.
