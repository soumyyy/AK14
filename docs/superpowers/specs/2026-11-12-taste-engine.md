# Taste engine

Status: built (2026-11-12, composer-6). Follows `2026-11-07-aesthetic-posts-rethink.md`.

## Goal

AK14 should produce a carousel the owner would post, without the owner correcting it first. The
owner cannot be asked about every change, so the engine carries their taste in three forms and
checks itself against each:

| Form | What it holds | Where | Checked by |
|---|---|---|---|
| Contract | Rules the owner's ratings imply, as pass/fail checks on a finished option | `Sources/CLI/TasteContract.swift` | `ak14 taste contract <reviewDir>` |
| Look | One edit per option: ground, type, grade, finish | `Sources/Core/Compose/Look.swift` | E2E tests, review sheets |
| Profile | What this person keeps and cuts, learned from use | `Sources/Core/Taste/TasteProfile.swift` | E2E test; the ranker's user signal |

Blind owner ratings remain the only ground truth (`tasks/lessons.md`, 2026-11-05). The contract
is a floor, not a score: passing it means no known complaint is repeated.

## 1. Contract

Each rule cites the rating that produced it.

| Rule | Source |
|---|---|
| No photo floats on a blank page | "so many white areas" (6d87c2 c1), dead-space tag (6d87c2 c2) |
| Photos sharing a slide share a setting | "multiphot have no coherance", mixed-event tag, "bad photo selection for slide 3" |
| The cover photo fills at least half the page | weak-cover tags |
| A cover title is large and plainly worded | "cringey cover text" (0f4392 c2) |
| One ground for the whole option | design rule (not yet rated) |
| No date captions | design rule (not yet rated) |
| No near-duplicate on the next slide | composer-4 calibration |

The last three design rules are Claude's and are marked so. If the owner's A/B picks go against
them, they are removed, not reweighted.

## 2. Look

`Look.of(direction)` reads the style axes; it names no concept.

- **Ground.** Every slide that shows background uses one ground. Textured paper is the default
  (owner, 2026-11-12). The near-black mat in the cover photo's hue is chosen automatically when
  the option's photos are dim (median mean luminance below 0.36), where paper would outshine
  them. Per-photo pastel tints were tried first and read as a slideshow.
- **Cards.** Square corners. A lone wide photo goes, in order of preference, edge to edge, across
  two slides, on a full-width square (80% of the slide), or on a full-width 4:3 band.
- **Type.** The cover title takes the whole band beside the photo, in Instrument Serif, or in
  tracked capitals when the option is dense or collaged. No script faces.
- **Words.** `TitleVoice` refuses comma triads and worn words. When the planner offered titles
  and all were refused, it falls back to the planner's name for the cover's own moment. When the
  planner offered none, there is no title: a scene label is not a cover line.
- **Grade.** `CarouselGrade` now reaches template-first options (it needs colour profiles, so
  legacy runs are unchanged).

## 3. Scene kinship

Two photos share a slide only if they read as one scene. Capture time and feature-print distance
could not separate the owner's accepted pairs from the rejected ones; the setting can.

`SceneKinship` maps Vision labels to settings (nature, sky, water, dining, ceremony, interior,
street, ride). Two photos are kin when they share a setting and have the same occasions (dining,
ceremony, ride, water), or were taken within 20 minutes. A photo with labels but no setting is
unknown, never a match. Photos with no labels at all give no evidence.

On the stored runs this flags the four original options the owner rated no or almost for
coherence (6a3c0b c1 and c2, 6d87c2 c1 and c2) and none of the three they rated yes.

It is a soft cost (5.0), below the slide limit (12.0).

## 4. Profile

`TasteProfile` counts kept and cut photos by trait: people (none, one, few, crowd), face size
(close, mid, far), frame (wide, tall, square) and setting. It stores tallies only.

- **Learning.** On export the app reads the run's interaction log. Photos in the exported
  carousel are kept. Photos the person deleted, replaced, or lost with a removed slide are cut.
  A run counts once.
- **Use.** The ranker's `userSignal` term (weight 0.10, previously always zero) is the mean
  smoothed keep-rate of a photo's traits; 0.5 with no evidence. A trait needs two observations.
- **Storage.** `Application Support/AK14/taste-profile.json` on the phone.

The ranker's bonus for three or more faces is now a bonus for a face at least 10% of the frame
height: the owner marked crowded frames and small faces down.

## 5. Measuring

- `ak14 taste review … --out .ak14-cache/taste/<name>`: recompose copies of stored runs.
- `ak14 taste contract <dir>`: the rules above, before and after.
- `ak14 taste ab <dir> <dir> <out>`: blind stored-original vs recomposition, with cut marks.
- Owner rating files are copied to `docs/taste/` on arrival. Review folders live under
  `.ak14-cache/taste/`, never in a temp folder.

## 6. Planner (prompt v11)

The planner is told that a moment is one scene in one setting, that faces must read on a phone
(one group line-up at most, vary people, place and detail), and that a cover title is 1-4 plain
words naming the place or occasion, or nothing. Three paid runs on 2026-11-12 (about $0.02) gave
"Hill Country", "Tea Country", "Days in the hills", "Tea gardens", and no title for a story it
could not name. All seven options pass the contract. They are not yet rated by the owner.

## 7. Owner result

Blind A/B, 2026-11-12, stored original vs composer-6: the recomposition won 4 of 5 rated pairs
(`docs/taste/owner-preferences-2026-11-12.json`). The loss was 6a3c0b c2, a mixed-occasion legacy
plan. One note: "the selection of photos could be nicer" (6d87c2 c1).

## 8. Developing a photo

What a person fixes before posting, and where each stands.

| Fix | State |
|---|---|
| Camera orientation | Already applied when a photo is read (EXIF). |
| Level a tilted horizon | Built. `Develop.straighten` turns the picture by the tilt Vision reports (0.8 to 4 degrees) and the renderer zooms just enough to hide the corners. Editable: a Straighten slider in the editor. |
| Exposure, warmth, saturation | `CarouselGrade` pulls each photo toward the set's median. |
| Perspective (leaning buildings) | Not built. Vision gives no vanishing points; it needs line detection and a manual control first. |

Vision's horizon is not dependable. Checked by eye on six photos: it levelled two open cloud
horizons correctly and "levelled" a foggy hillside so that the trees leaned. Its confidence is
always 1.0. So levelling runs only on an open horizon: sky or sea at 0.8 confidence, no label for
ground that can slope, and no face near the border. On the owner's folder that is 3 of 412
analysed photos, out of 39 with a tilt in range. None of the 21 photos in the 2026-11-12 run
qualified, so no owner has yet seen a levelled slide.

## 9. Owner ratings of the planner v11 runs

`docs/taste/owner-verdicts-2026-11-12.json`: of 7 options, 3 yes, 3 almost, 1 no. The page showed
five of the options twice by mistake (before and after sheets were the same file). The two marks
agreed on 2 of the 5 and differed by one or two steps on 3. A single yes/almost/no mark is that
noisy; blind A/B pairs are the measure to trust. The rate page now asks once for an unchanged
option. One note: the last image of 3c0f61 c2 "is not aesthetic".

## 10. How the people come out

Owner, 2026-11-12: a photo is also judged by how the people in it come out (face, posture,
unflattering frames). Before this, the screening model flagged only other people's bad moments,
flagged 0 to 3 of 88 photos, and the flag only kept a photo off the cover.

The screening model (triage v5) now answers, for every photo, "would each prominent person, the
owner included, be glad this exact frame was posted?": none, good, ok or poor. Poor means eyes
shut, mid-word, a grimace, slumped or awkward posture, an unkind angle, a hidden face, or someone
not ready. One such person makes a group frame poor. It is about the moment, not attractiveness.

| Where | Effect |
|---|---|
| Ranking | poor lowers a photo's score by 30%, good raises it by 8% |
| Planning pool | poor photos are dropped first |
| Planner (v12) | sees the mark; must not choose poor; prefers good within a moment |
| Cover | a poor photo is never a cover |
| Contract | "everyone shown comes out well" fails if a poor photo is shown |
| Bursts (on device) | the frame kept is judged half by its worst readable face, not only the average |

Two paid runs, 2026-11-12: 6 and 7 of 88 photos marked poor, 5 the same in both, none used. The
four viewed by eye were fair: a from-below selfie mid-word, a face hidden behind another person,
two with faces covered by headsets. The burst change is not measured.

### Owner ratings of those runs (c9)

`docs/taste/owner-verdicts-2026-11-12-c9.json`: 3 yes, 2 no. Each no became a rule.

| Owner said | Cause found | Rule |
|---|---|---|
| "Bad first page and selection of photos" (e98b2e c2) | It opened on an empty hillside though four photos were marked good | The first page shows someone who comes out well, when the story has one |
| "In the later photos, the faces aren't really selected well" (a05714 c1) | A group selfie was bridged across two slides and the seam ran through people | No slide edge cuts through a person (a body, or within a face's width of a face) |

Both are search costs and contract rules. On the stored c9 layouts the contract now flags both
rejected options; the recomposition (`.ak14-cache/taste/c10`) clears them. The three options
rated yes are not flagged. The remaining broken rule is a05714 c2 slide 5 (two settings on one
slide), an option the owner rated yes.

Known gap: "The wedding day" run has no wedding photo. The on-device shortlist of 88 is chosen
before the owner's brief is read, so photos the brief asks for may never reach the model. In that
run the screening model gave every chosen photo emotional value 0.

## 11. The brief chooses the photos

"The wedding day." produced no wedding photo, for two reasons:

1. **Event.** With no event named, the largest event (448 photos, the hill trip) was used. The
   wedding was a separate 10-photo event. Now, when there is a brief and nobody picked an event by
   hand, the planner sees every event and keeps to the one occasion the brief describes (no
   recap). In the app, tapping an event still restricts to it.
2. **Shortlist.** Only the device's diverse shortlist (70 of 226 moments) reached the screening
   model, and the shortlist cannot read the brief. With a brief, every distinct moment (up to 240)
   is now screened, in calls of at most 100 photos. Cost per run rose from about $0.006 to $0.012.

The planner also once returned 3 sequence intents for 5 photos three times running, which threw
away its whole story. Intents are a soft hint, so a short list is now padded instead.

Result, 2026-11-12 (`.ak14-cache/taste/c13`): both options are the wedding (the stage portrait,
the meal, guests), title "The wedding day", contract clean.

The same-setting check no longer counts the tail of a photo carried over from the previous slide
(under 15% of the slide). With that, on the owner's c9 ratings the contract flags exactly the two
options rated no and none of the three rated yes.

### Owner ratings of the wedding run (c13)

`docs/taste/owner-verdicts-2026-11-12-c13.json`: c1 no, c2 almost ("last two slides aren't really
aesthetic").

| Seen | Earlier evidence | Rule |
|---|---|---|
| c1 opened on a girl alone in a hotel lobby looking down | Same photo was the last image the owner called "not aesthetic" (3c0f61 c2) | Triage v6: someone idle, waiting or on a phone in a lobby or corridor is "ok" at best. Planner v13: show the occasion itself |
| c2's last two slides were a half-eaten meal bridged across two slides | Same bridge in 3c0f61 c1, rated no | A plate, drink or detail never spans two slides (search cost 14). Planner v13: food only when it looks good |

c1 lost its planned cover because that photo was also the plain baseline's cover, so the search
fell back to the next photo marked good: the lobby photo.

Rerun (c14): the lobby photo is marked "none", emotional 0, and is not used; no detail is
bridged; both options open on people (a selfie and a group by the water). The planner still uses
the banana-leaf meal, the only food photo of the wedding, on one slide. Not rated.

### Edge to edge and the roll's strongest story (c15-c18)

c14 ratings (`docs/taste/owner-verdicts-2026-11-12-c14.json`): c1 almost (dead space), c2 no
("first picture isn't flattering for anyone"). Instead of two more rules, a hand-made ceiling from
the same roll (`.ak14-cache/taste/proto-1`: edge-to-edge 4:5 crops, wide views across two slides,
one grade, photos chosen for shared light) was shown beside the engine. The owner: a real step up.
They do not use Instagram, so the targets come from published carousel guides (research summary
in the planner prompt): strongest frame first, quiet closer, varied distance, shared mood, one frame
per scene, 6-10 photos, no text on photo slides.

| Change | Where |
|---|---|
| `edge` family: full-bleed single page, 2- and 3-slide bridges (4:5, 3:4); no shared card pages; any option may use it; others only when one-per-slide breaks the owner's slide limit | `authored-pages.json`, `PageSearch.edgeFamily`, `ComposerEngine.bestSearch` |
| Edge full page may keep 55% of a wide photo when every face survives (a plate fills one slide instead of bridging) | `SlotAssignment.edgeCropFloor` |
| A wide group photo that can neither fill nor bridge runs the full width of its slide, whole | `PageSearch.edgeBand` |
| Triage v7: `visualValue` (how the frame looks full screen, brief-independent) and `onBrief`; a frame's strength is the higher of moment and look | `triage.system.md`, `TriageScore.strength` |
| Planner v14: how the post is shown, the research rules, directions differ by selection and cover | `planner.system.md` |
| Thin brief: on-brief visual-4+ frames below 3 or a third of those elsewhere (with 6+ elsewhere) -> c2 is the roll's strongest story, planned without the brief | `ArtDirector.strongestStory` |
| Triage batches of 60 with an 8,000-token cap (v7 replies overflowed 5,000 at 100 photos and lost 200 photos) | `ArtDirector.triage` |

c18 ("The wedding day."): c1 wedding edge to edge (no lobby photo, no meal), c2 "Tea hills", the
roll's strongest story, c3 a reordering of c1. No brief (c16): misty hills, two options with mostly
the same photos. Not rated.

Known gaps: wide group photos still sit on a band of paper; options under one brief share most
photos; the cover title is still drawn on an edge cover.

### Goal: the research contract on both standing briefs (c19-c20, 2026-11-13)

Goal set without the owner's ratings: on the IMG roll, with no brief and with "The wedding day.",
every designed option passes the contract, now including four research rules (every slide edge to
edge, no text on photo slides, 5-10 slides, two options share at most half their photos), and at
least one option per brief stands beside the hand-made proto-1.

| Found | Fix |
|---|---|
| Edge never offered when every photo was landscape: the family filter matched slot shapes | `candidateFamilies` counts edge as fitting any photos (it crops) |
| Cover title re-added by the final resolver, in a script face | `addCoverTitleIfNeeded` returns on edge covers |
| A seam through people allowed by assignment, charged only by the critic | Edge bridges are infeasible when `seamCutsPerson` |
| Two frames of one line-up on neighbouring slides | Edge lookalike anywhere in the post costs 6 (above a white card) |
| Planner could not know which photos run small | `PageSearch.fillsEdge` marks them SHOWS SMALL in the planner notes (planner v15) |
| Planner still made a SHOWS SMALL photo a moment of its own | Edge search drops that moment while 5+ photos remain |
| Options repeating each other | Planner v15: directions share at most half their photos; the contract checks it. Dropping a repeat in the composer was tried and reverted: it renumbers options and breaks stored edits |

Result (runs20 recomposed, `.ak14-cache/taste/r20o`, `r20w`): no brief 0 broken rules; wedding
1 (the stage line-up runs small: it is the moment's only frame and the wedding has 5 photos).
No-brief c1 opens on a girl looking into the mist and closes on the misty forest across two
slides; it stands beside proto-1. The wedding's strongest-story option holds; the wedding itself is
limited by its pool.

## 12. Not built

- A fitted preference scorer: 9 rated options still have layouts; that is too few to fit.
- In-app like or cut marks, and a side-by-side option view.
- Using the profile in the planner prompt.
