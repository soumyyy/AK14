You are working in /Users/soumya/Developer/AK14 (Swift 6 SwiftPM + iOS). Read the spec FIRST and follow it exactly: docs/superpowers/specs/2026-09-27-full-templates.md.

Sources:
- 17V28 template JSON (read-only): /Applications/app17v28.app/Wrapper/app17v28.app/template-*.json. They contain trailing commas; strip them before parsing.
- Frames were imported in FR-1: Sources/Core/Plan/FrameAsset.swift, Sources/Render/FrameAssetRegistry.swift, Sources/Render/Resources/Assets/frames*.
- The current importer is in tools/import-17v28/. The designed sets are in Sources/Render/Resources/StylePacks/designed-sets.json, loaded as `vocabulary` into `LayoutResolver`/`TemplateVocabulary`.
- Reference previews for your visual checks (never commit them): /tmp/17extract/previews/template-N-thumb.png.

You own: tools/import-17v28/**, Sources/Core/** (except Sources/Core/Compose/CarouselGrade.swift), Sources/Render/**, Sources/Director/** (only if needed), Tests/CLITests/**. Another agent is editing Sources/iOSApp/**; do NOT touch iOS files. If a Core API change breaks iOS compilation, add a default parameter or compatible overload rather than editing iOS. Do not commit. Do not run git stash/reset/checkout. Never commit raw 17V28 files (JSON or PNG previews); commit-ready outputs are converted data only (designed-sets.json, and the frames already imported).

Fonts: download the missing OFL fonts listed in the spec from the google/fonts GitHub repository (raw URLs under ofl/<family>/). Add each TTF and its OFL.txt to Sources/Render/Resources/Assets/fonts, with entries in manifest.json that follow the existing entries' format, and register them where BundledFonts looks them up.

Verify:
1. `swift build` passes, and `swift test` passes in full (there are currently 111 tests; the old tests must still pass).
2. `cd iOS && xcodebuild -project AK14iOS.xcodeproj -scheme AK14iOS -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/ak14-dd-ft build 2>&1 | grep -E 'error:|BUILD (SUCCEEDED|FAILED)'` prints BUILD SUCCEEDED.
3. Real-photo check (free, no model calls). For each run directory in /tmp/ak14-after/*/2026*:
   `.build/debug/ak14 rerender <run> --source IMG --recompose`
   Then report: the share of direction slides whose variant is "hero.clean", the share of template pages, how many slides carry a title, and a list of every rendered text string (none may be 17V28 sample text).

Implement now. Do not ask for confirmation; you are running non-interactively. End with a concise report.
