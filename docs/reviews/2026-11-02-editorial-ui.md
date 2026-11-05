# Editorial interface pass

Superseded by the owner’s selected [dark studio direction](2026-11-02-studio-ui.md).

The owner rejected the previous interface. This pass changes the visual structure across Photos, Review, settings, and the carousel editor.

## Direction

Warm cream surfaces, dark text, and the existing deep green brand color. Serif headings distinguish the import and review steps. Controls retain native system typography. The default direction was selected while the optional style preference question remained unanswered.

## Changes

- Photos uses a compact date-range button. Native From and To fields open in a sheet and prevent inverted ranges.
- The photo grid omits repeated borders and checkmarks while the whole range is included. Partial selection still shows selection state. Accessibility continues to expose each photo's selected state.
- The mode labels are Find the best and Pick my photos. Counts distinguish a complete date range from a manually selected subset.
- Review shows the photo strip without another container. The brief is shorter, and its character counter appears near the limit.
- Settings retains invite access and privacy information. The Worker URL moves into Advanced connection settings.
- The carousel selector uses compact horizontal previews and slide counts, leaving more height for the canvas. Live cover previews and direct editing remain intact.
- Primary actions use a consistent solid green button with an explicit full-size hit target. Share remains secondary.

## Verification

The final signed physical-iPhone build passes and is installed on the paired phone. `EditorUITests.testEditedOptionSurvivesSwitchingAndSave` passed after the primary-button hit-area correction. `ScreenTourUITests.testEditorialFlow` passed after the compact date filter and selection changes. The latter opens the date sheet, checks From and To, and captures Photos, Review, and the carousel.

Physical test results:

- `/tmp/ak14-editorial-verified.xcresult`: editing, option switching, saving, and the initial screen tour passed.
- `/tmp/ak14-editorial-final-checks.xcresult`: the revised screen tour and date-sheet checks passed. The separate import test stopped at the exact-mode switch because the floating video-call window covered its selector. This run is not recorded as wholly passing.

Screenshots were inspected from the physical test attachments. The call window obscures parts of the upper-right area. There was no simulator use. Engine code did not change in this interface pass; the earlier 201-test package result remains the engine evidence.
