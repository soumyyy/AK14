You are working in /Users/soumya/Developer/AK14 (Swift 6 SwiftPM + iOS). Read the spec FIRST and implement all of it: docs/superpowers/specs/2026-09-27-designed-look-v1.md.

You own: Sources/Core/**, Sources/Render/**, Sources/Director/** (the planner prompt and schemas only if needed), and Tests/CLITests/**. Another agent is editing Sources/iOSApp/** and Tests/iOSAppUITests/** at the same time; do NOT touch those. If a Core API change would break iOS compilation, add defaulted parameters instead of editing iOS. Do not commit. Do not run git stash/reset/checkout.

Useful facts:
- Text elements already exist: `ResolvedElement(kind: .text, …)` with fontID, fontSize, textColor, alignment, textRole, tracking and line spacing. The renderer draws them multi-line, and the documents carry them.
- Fonts are in Sources/Render/Resources/Assets/fonts (look up the IDs in manifest.json).
- `TemplateVocabulary.storyTitle` already resolves the title text.
- PhotoFeatures carries faces, humans and saliency; check Sources/Core for the exact field names.

Verify:
1. `swift build` passes, and `swift test` passes in full (currently 115 tests).
2. `cd iOS && xcodebuild -project AK14iOS.xcodeproj -scheme AK14iOS -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/ak14-dd-look build 2>&1 | grep -E 'error:|BUILD (SUCCEEDED|FAILED)'` prints BUILD SUCCEEDED.
3. Run the real-photo check in the spec, and report the numbers.

Implement now. Do not ask for confirmation; you are running non-interactively. End with a concise report.
