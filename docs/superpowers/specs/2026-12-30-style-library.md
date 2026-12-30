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
5. The app draws eight covers and all of the first look, draws the others when opened, and exports from the originals.

`StoryEngine` runs these steps for both the app and the command line, so tests on the Mac cover what the phone runs.

## Which photos count

`PhotoSieve` decides before anything else does. A camera writes its model or a place into every picture; an image saved from a chat or the web has neither, and its date is the day it was saved. When the app chooses, saved images are left out unless there is little else, and screenshots, forms and pages of text always are. Hand-picked photos are all used: every photo in "Pick my photos" or a share, and in "Find the best" each photo the person tapped, with the app choosing the rest. Dates and places are only printed when a camera recorded them.

## Rules every look keeps

- **Photos keep their shape.** A landscape keeps about three quarters of itself and is never cropped to a portrait (`Board.shapes`). When a slot asks for more, the photo hangs whole. Round windows are exempt.
- **Only facts are printed.** Town, day, date, time and counts. No captions with opinions, no invented chats. When there is nothing left to say, the space stays empty.
- **Words can be read.** Over a photo, `Board.line` picks light or dark type from what is behind it.

## The judge

`LookJudge` scores a finished layout: cropped or covered faces, empty pages, weak covers, repeats, look-alikes side by side, faint, tiny or colliding words, too many words. `StyleLibrary.judged` lays every look out six ways and picks **eight** as a set, so openers, titles, cover designs and moods differ. Its rules are written down, run on the device, and are never shown to the person. Remix uses it too.

There is no model in this step. An earlier model critic agreed with the owner's blind ratings on 60 of 108 pairs, which does not justify the wait, the cost or sending finished posts out. With AI on, a model scores the photos and does nothing else.

## The old engine

The app no longer uses the planner, `ComposerEngine`, `LayoutResolver` or the 17V28 layouts. They stay in the package, with their tests, for `ak14 run` and as the owner's backup.

`ak14 styles <folder> --out <dir>` renders every look on the Mac. Tests: `Tests/CLITests/StylesE2ETests.swift`.

## Themes: looks as data

The owner asked for grown-up, cooler looks and a way to scale them. Coded looks do not scale, so most new ones should be themes in `Sources/Core/Resources/themes.json`:

- **Pages** say where photos and words go, in fractions of a slide. A page can span two slides. Words are patterns such as `{town}, {date}`; a pattern with no facts behind it is left off.
- **Themes** say how it looks: ground, ink, accent, four type faces, photo treatment, mood, and which pages it uses in what rhythm.

`ThemeLibrary` picks pages by how well the waiting photos fit them. Any theme can use any page. Twelve themes and 30 pages ship. `ThemeLibrary.problems` and the end-to-end tests check the file.

Every look has a mood (quiet, editorial, after dark, bold, playful, retro). The judge spreads its eight choices across them.

**17V28.** The rules for grown-up pages came from studying its finished templates: small photos on open space, one script word against a plain face, tiny typewriter captions, deep grounds, black and white, no cartoon stickers. The pages here are our own; none of its images, text or template geometry is used in themes. The 196 imported pages were considered, but in 4:5 most are the same 2x2 grid.

**Delivery.** The Worker serves `themes.json` at `/v1/themes`, and the app asks for it at launch (`ThemeUpdates`). See `backend/worker/README.md`.

## Adding a look

Prefer a theme. Write code only when a look needs its own objects (tape, tickets, film).


Add a `CarouselStyle` to `StyleLibrary.all`. The end-to-end test runs every look at ten story sizes, two aspects and both orders, and fails if a cut runs through a person, a slide has no photo, or the result is not repeatable.
