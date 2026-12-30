# Style library

2026-12-30. The owner pointed at https://trycarouselai.com/ as the reference: its carousels are the bar, and AK14 should be the better product around them.

## What changed and why

From November the engine was steered by single complaints until every option was a run of bare full-bleed photos. The reference shows the opposite: one continuous designed strip, several photos to a page, type, and objects that cross the swipes. The style library restores design on top of the existing canvas document, renderer and editor. Bare-photo options from the planner stay in the app, listed after the looks.

This replaces two earlier decisions:

- Looks have names and are shown by name. (Before: open directions only, never named.)
- Looks may carry words. Every word is a fact from the photos or a short line about what a photo shows. (Before: no text on edge-to-edge options.)

## What makes it better than the reference

| Reference | AK14 |
|---|---|
| Up to 30 hand-picked photos | Picks from the whole roll (458 in the test roll) |
| Stock stickers | People lifted out of the user's own photos, plus drawn stickers |
| Made-up copy ("Nobody set an alarm…") | Real dates, times, counts and towns |
| Web upload flow, watermark on the free plan | On device, no watermark, no model call needed |
| No face on a cut | Same rule, and no cut through a body, and nothing pinned over a face |

No reference artwork, names, text or layouts are used. All art is drawn in code.

## How it works

1. `StyleStoryBuilder` picks up to 26 photos (balance of people, places and details, no near copies), orders them, and gathers `StoryFacts`. With an exact set it uses every photo.
2. `PlaceIndex` names towns from a bundled GeoNames list (CC BY 4.0). Coordinates never leave the device.
3. Each `CarouselStyle` lays out a `Board`, which keeps cuts off people and stickers off faces. The result is a `CanvasDocument` whose objects are single layers, however many slides they cross.
4. `DocumentRenderer` draws grounds (`StyleGround`), art (`StyleArt`), paper mounts, and cut-outs (`SubjectCutout`, Vision foreground mask).
5. The app renders half-size drafts of every look, sharpens the one that is opened, and exports from the originals.

`ak14 styles <folder> --out <dir>` renders every look on the Mac. Tests: `Tests/CLITests/StylesE2ETests.swift`.

## Adding a look

Add a `CarouselStyle` to `StyleLibrary.all`. The end-to-end test runs every look at ten story sizes, two aspects and both orders, and fails if a cut runs through a person, a slide has no photo, or the result is not repeatable.
