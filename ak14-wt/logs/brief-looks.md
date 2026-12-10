You are working in /Users/soumya/Developer/AK14 (Swift 6, iOS 26 SwiftUI; the Xcode project is in iOS/). You may ONLY edit:
- Sources/iOSApp/Editor/CanvasEditorView.swift
- Sources/iOSApp/Editor/EditorModel.swift
- Tests/iOSAppUITests/EditorUITests.swift (add to it; do not weaken existing assertions)
Do not touch any other file. Do not commit. Do not run git stash/reset/checkout.

## Context
- The options screen embeds `CanvasEditorView(model:)`. `EditorModel` owns a `CanvasDocument` (Sources/Core/Document/CanvasDocument.swift).
- Photo layers have `adjustments: PhotoAdjustments?` with `exposure` (EV), `contrast`, `warmth` and `saturation` (all 0 = neutral). Warmth is positive = warmer. Both renderers apply them through Sources/Render/PhotoAdjustmentFilter.swift; previews come from `requestPreview()` after every `change(...)`.
- Generated carousels already carry a subtle automatic grade in these fields, so the sliders must start from the layer's current values, not from zero.

## Goal: "Adjust" controls for the selected photo (spec CS-8, editor half)
1. When a photo layer is selected (and not in crop mode), `elementControls` gains an "Adjust" button. It reveals four compact sliders:
   - Brightness: exposure, range −1...+1 EV
   - Contrast: −0.5...+0.5
   - Warmth: −0.5...+0.5
   - Saturation: −0.6...+0.6
   Each slider shows a small signed value. The panel must fit an iPhone 17 Pro screen without pushing Save/Share off-screen; a compact sheet with `.presentationDetents([.height(…)])` is acceptable if inline space is too tight.
2. **Performance and undo:** do NOT re-render on every slider tick. Keep a local draft while dragging, and commit once when the drag ends (Slider `onEditingChanged` false) with ONE `model.change("photo_adjusted", layerID:)` call, so one drag is one undo step. While dragging, a lightweight SwiftUI approximation over the selected layer's area is optional. The rendered preview updates after commit.
3. "Reset" returns the four values to 0 as one undo step. "Apply look to all photos" copies this layer's four values to every photo layer in the document as one undo step (the event name "look_applied_all").
4. Add `EditorModel` methods `adjust(_ id: String, _ adjustments: PhotoAdjustments)` and `applyLookToAll(from id: String)`, each built on `change(...)`. Add nothing else to the model API.
5. Accessibility:
   - sliders are labelled "Brightness", "Contrast", "Warmth" and "Saturation", with values read as percentages
   - the Adjust button carries the identifier "adjustPhotoButton"
   - keep all existing identifiers and labels: "newSlideText", "selectedTextField", "elementControls", "emptyElementControls", "Add text", "Undo edit", "Redo edit"
   - containers with an identifier use `.accessibilityElement(children: .contain)`
6. UI test: add `testAdjustPhotoWarmthIsUndoable` to Tests/iOSAppUITests/EditorUITests.swift. Reuse the existing test's launch and navigation steps (factor them into a private helper if you like, but keep the existing test's behaviour identical). Then: tap the centre of the slide image to select the photo; tap "adjustPhotoButton"; move the Warmth slider (`adjust(toNormalizedSliderPosition: 0.8)`); assert "Undo edit" is enabled; tap it; assert it is disabled again.

## Verify
`cd iOS && xcodebuild -project AK14iOS.xcodeproj -scheme AK14iOS -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/ak14-dd-looks build 2>&1 | grep -E 'error:|BUILD (SUCCEEDED|FAILED)'`
It must print BUILD SUCCEEDED. You cannot run the simulator UI tests; the reviewer will. If SwiftUI times out type-checking, split views into smaller subviews.

Implement now. Do not ask for confirmation; you are running non-interactively. End with a short report.
