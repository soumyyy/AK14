# Taste engine review and redesign

Status: proposal (2026-11-13). Follows `2026-11-12-taste-engine.md`. No code changed.

Line numbers are from the working tree on 2026-11-13, which has uncommitted edits in
`PageScore.swift`, `PageSearch.swift`, `CropPlanner.swift` and `SlotAssignment.swift` (bridge
budget, `mainGroup`). Sheets viewed: r21o, r21t, c14, proto-1. The r22o and r22t folders were
removed while this was written, so they were not viewed.

## Summary

- The same taste rule is written in up to six places with different numbers, and two of those
  places are added together, so several rules are charged twice.
- The contract now contradicts itself and the engine: it has a cover-title rule and a no-text
  rule, and the engine builds a paper-band slide that the contract always fails.
- The critic's cost no longer tells yes from no. On the 27 marks since 2026-11-12 the mean cost
  is 0.29 for yes, 0.24 for almost, 0.17 for no.
- The owner's most repeated recent note, a weak last slide (four notes), is checked nowhere
  except the planner prompt.
- Proposal: one rule table in Core that the search, the critic, the contract and the planner
  notes all read; a single per-photo `Subject` that every crop and seam check uses; tiers
  instead of free weights; and the vision model as judge, validated on held-out owner ratings,
  before any weight is fitted.

## 1. Review

### 1.1 Where rules live today

| Layer | File | What it holds |
|---|---|---|
| Screening prompt | `Sources/Director/Resources/Prompts/triage.system.md:11-45` | emotional, visual, people good/ok/poor, idle people, food |
| Ranker | `Sources/Core/Reduction/Ranker.swift:70-86`, `:110-139` | readable-face bonus, poor -0.30, good +0.08, weak-pool filter |
| Planner prompt | `Sources/Director/Resources/Prompts/planner.system.md:12-66` | cover, closer, mood, distance, one frame per scene, overlap, length |
| Director | `Sources/Director/ArtDirector.swift:140-152`, `:346-352` | thin-brief thresholds, length advice, SHOWS SMALL note |
| Search weights | `Sources/Core/Compose/PageScore.swift:3-41` | 25 weights and 5 search widths |
| Search logic | `Sources/Core/Compose/PageSearch.swift` | moment drop `:151-162`, dead space `:201-224`, cover choice `:514-558`, costs `:428-487` |
| Slot vetoes | `Sources/Core/Layout/SlotAssignment.swift:33-67` | crop floors, seam veto, tiny-face cost, hero size |
| Crop | `Sources/Core/Layout/CropPlanner.swift:6-135` | person sizes, main group, faces fit, salient retention |
| Critic | `Sources/Core/Taste/TasteCritic.swift:44-68`, `:86-186` | nine finding kinds with their own weights |
| Rerank | `Sources/Core/Compose/ComposerEngine.swift:128-139` | search score minus critic cost minus overlap |
| Contract | `Sources/CLI/TasteContract.swift:15-66`, `:82-85` | 13 pass/fail rules plus option overlap |
| Look | `Sources/Core/Compose/Look.swift:16`, `:43-45`, `:112-126` | dim-photo ground, caption removal, title words |

### 1.2 The same rule in several places

| Rule | Places | Problem |
|---|---|---|
| Seam through a person | hard veto `SlotAssignment.swift:53-54`; second hard veto with another test `:56` (`TemplateVocabulary.swift:542-555`); soft 14.0 `PageSearch.swift:463-466`; critic 6.0 with a third test `TasteCritic.swift:105-114` | Three geometric tests. `cutsPerson` counts bodies from height 0.1 with a face-width margin (`CropPlanner.swift:12-16`); `subjectCrossesSeam` counts bodies from 0.2 with no margin. On edge pages the soft 14.0 can never fire because the veto runs first. |
| Dead space | search `PageSearch.swift:201-224`; critic `TasteCritic.swift:122-128`; contract `TasteContract.swift:16-18` and again as "edge to edge" `:55-59` | Search and critic are summed at `ComposerEngine.swift:134`, so it is charged twice. |
| Weak cover | search `PageSearch.swift:219-221`; critic `TasteCritic.swift:147-153`; a third threshold 0.45 in `ComposerEngine.swift:733` | Charged twice; two thresholds. |
| Lookalikes | search 2.0 / 0.8 / 6.0 `PageScore.swift:33-36`, `PageSearch.swift:473-486`; critic 2.5 `TasteCritic.swift:157-171` | Charged twice with different shapes (flat vs distance-scaled). |
| Mixed setting | search 5.0 `PageScore.swift:16`; mixed-moment 2.0 `:13`; critic 0.9 `TasteCritic.swift:65` | The comment admits the double charge. Moot on edge pages (one photo per slide). |
| People come out badly | prompt `triage.system.md:40-45`; ranker `Ranker.swift:122`, `:134`; planner `planner.system.md:29`; critic `TasteCritic.swift:115-118`; contract `TasteContract.swift:22-24` | The search itself never sees it: a `mustInclude` photo marked poor is placed without cost. |
| First page shows someone | hard filter `PageSearch.swift:520-521`; face gate 0.05 `:540-544`; critic `TasteCritic.swift:99-103`; contract `:25-27` | Filter and finding use different definitions of "the story has one". |
| Readable faces | ranker 0.10 of frame `Ranker.swift:76`; slot 0.04 of slide `SlotAssignment.swift:63`; critic 0.045 `TasteCritic.swift:53`; opener 0.05 `PageSearch.swift:542` | Four thresholds for one idea. |
| Options differ | planner `planner.system.md:41`; soft 3.0 `ComposerEngine.swift:50`; contract 0.5 `:52`; legacy 0.7 `:278` | Three numbers. r21t options shared 73% and nothing stopped it. |
| Length | planner 1-20 `planner.system.md:33`; advice 6-10 / 8-12 / 10-15 `ArtDirector.swift:346-352`; contract 5-20 `TasteContract.swift:63-65` | The spec still says 5-10. |

### 1.3 Contradictions

1. `planner.system.md:41` says two directions share at most half their photos; `:57` says "Do
   not force photo overlap quotas".
2. `planner.system.md:12` says one photo per slide, edge to edge. The same prompt still asks for
   grouping, overlap, decoration and whitespace axes (`:44-50`), `keepTogether` (`:58`) and says
   a label "may be printed on the cover" (`:55`). The contract forbids text
   (`TasteContract.swift:60-62`).
3. The contract holds both "a cover title is large and plainly worded" (`:34-39`) and "no text
   on photo slides" (`:60-62`). The search still pays 1.5 for a titled cover
   (`PageScore.swift:5`, `PageSearch.swift:438`), which an edge cover can never earn.
4. `PageSearch.edgeBand` (`:770-782`) builds a paper slide on purpose. The contract rule "every
   slide is edge to edge" then fails it. Both r21o options end on that slide; the owner wrote
   "needed zoom" and "last slide is mid".
5. `tasks/lessons.md` (2026-09-26) says every aesthetic rule is a soft cost. The seam rule is
   now a hard veto. That is right, but nothing says which kind a rule is.
6. `PageScore.swift:1` says it holds every weight the search uses. It does not: 2.0 at
   `PageSearch.swift:452`, 0.4 at `:217`, and 2.0 / 0.3 at `SlotAssignment.swift:63-65`.

### 1.4 Fragile numbers

- **Order by coincidence.** White card 5.0 < edge lookalike 6.0 < slide over limit 12.0 < seam
  and bridged detail 14.0. The comments define each by its neighbours ("more than a white
  card"). Changing one silently reorders the rest.
- **`freeBridges = 2`** (`PageScore.swift:25`). A constant, taken from one note on a 13-slide
  post. A 6-slide post with two bridges is a third split.
- **`blankCoverage = 0.58`** (`TasteCritic.swift:50`). Set between three rated cards.
- **`lookalikeDistance = 0.25`** (`TasteCritic.swift:58`). Calibrated on one roll.
- **`edgeCropFloor = 0.55`, `cropFloor = 0.65`** (`SlotAssignment.swift:4-5`). Area kept, not
  subject kept: the same floor for a face and a hillside.
- **`mainGroup` gap** (`CropPlanner.swift:27`): 1.5 times the median box width, on x only. Three
  tiny faces set the gap for the whole frame.
- **Thin brief** (`ArtDirector.swift:140-141`): 3 and 6, with a note that the counts swing from
  1 to 10 between runs.
- **Dead weights on edge pages**: `authoredPage`, `gridPage`, `authoredNeighbour`,
  `repeatedPage`, `monotony`, `titledCover`, `tonedCard`. They only matter on the card fallback.

### 1.5 What has no check

| Owner note | Count | Where handled |
|---|---|---|
| Last slide weak ("last slide is mid", "last image is not aesthetic", "last two slides") | 4 | Planner prompt only (`planner.system.md:16`) |
| Photo choice ("selection could be nicer", "bad selection") | 4 | Planner prompt only |
| Too many bridges | 1 | Search only; no critic or contract rule |
| Detail across two slides | 2 | Search only (`PageSearch.swift:460-462`) |

## 2. Design: one rule table

### 2.1 Shape

One file, `Sources/Core/Taste/TasteRules.swift`. Each rule is a row:

| Field | Meaning |
|---|---|
| `id` | stable key, such as `seam-through-person` |
| `statement` | one plain sentence; used by the contract report, the planner notes and the rate page |
| `kind` | `hard` or `soft` |
| `tier` | for soft rules: 1 breaks the post, 2 noticeable, 3 preference, 4 tie-break |
| `scope` | photo, placement, slide, neighbours, option, or option set |
| `evidence` | the ratings that justify it (`a05714 c1 no`), or `research`, or `design (unrated)` |
| `measure` | one function from what is shown to a list of (slide, amount 0...1) |

`measure` reads one description of what is shown: per slide, each photo with its frame, crop,
`Subject` (section 3) and screening mark. A search step and a finished `ResolvedSlide` both
convert to it. That is the only place a rule is computed.

Every reader uses the same rows:

- **Search**: hard rows prune; soft rows cost `tierWeight * amount`.
- **Critic**: evaluates the rows on finished slides. It reports findings; it adds no cost of
  its own. The rerank at `ComposerEngine.swift:134` then stops charging twice.
- **Contract**: lists every hard row and every tier 1-2 row that is broken. `ak14 taste
  contract` prints the rule id and its evidence.
- **Planner notes**: the per-photo notes (`SHOWS SMALL`, people marks) are produced from rows
  with scope photo. The prompt's rule lines carry rule ids, and an end-to-end test fails when a
  prompt cites an id that does not exist.

No row names a concept or a template. Rows judge a finished post, so every option is held to
the same table and stays equally postable.

### 2.2 Hard and soft

A rule is hard only when breaking it damages a person or the owner's instruction, and when a
fallback exists.

| Hard | Fallback when nothing satisfies it |
|---|---|
| No slide edge or crop edge through a person in the subject | show the photo another way (section 3.3) |
| A photo marked poor is not shown, unless the owner picked the exact set | drop the photo, then the moment |
| Exact set and keep-order are honoured | none needed |
| At most 20 slides | drop the weakest optional photos |

Everything else is soft. This keeps the 2026-09-26 lesson (no hard aesthetic rules) and states
the exception.

### 2.3 Tiers instead of free weights

Tier weights are four numbers, each about four times the next (for example 12, 3, 0.8, 0.2).
A rule belongs to a tier; it has no weight of its own. The order between rules is then written
down, not implied by neighbouring constants. A rule moves tier only with a new owner rating
recorded in its `evidence`. Within-tier weights are fitted later, if the data allow (section 4).

Starting assignment:

| Tier | Rules |
|---|---|
| 1 | a slide not edge to edge; a detail across two slides; the same frame twice; first page shows no one who comes out well when the story has one; over the owner's slide limit |
| 2 | bridges over budget; weak closer; faces too small to read; two options share over half their photos |
| 3 | story rank; planner cover order; same distance on neighbouring slides |
| 4 | card-fallback page preferences |

Rules that only exist for card pages (dead space, mixed setting, one ground, cover title,
monotony) move to a `cards` group that is read only when the card fallback is in use.

### 2.4 What moves where, in order

1. **Table and readers, no behaviour change.** Create `TasteRules`. Move the constants from
   `PageScore.swift:3-40`, `TasteCritic.Weights` (`TasteCritic.swift:44-68`), the literals at
   `PageSearch.swift:217`, `:452`, `:542` and `SlotAssignment.swift:63-65` into rows with their
   current numbers. `PageScore` keeps only the search widths (`:41`). `TasteContract.swift:15-66`
   becomes a filter over the table.
2. **One computation per rule.** `PageSearch.tasteCost` (`:201-224`) and the critic's loops
   call the row's `measure`. Remove the critic term from the rerank sum for rows the search
   already charges.
3. **Resolve the contradictions** (section 1.3): delete the cover-title contract rule and the
   `titledCover` bonus on edge; delete `planner.system.md:57`; move the style axes and
   `keepTogether` out of the edge prompt; make the paper band a tier 1 cost instead of a
   designed page.
4. **Add the missing rows**: weak closer, bridge budget as a share of slides, poor photo in
   search.
5. **Tiers** replace the copied numbers.
6. **Subject model** (section 3) replaces the three seam tests and the four face thresholds.

Steps 1 and 2 must give byte-identical layouts on the stored runs. Steps 3 to 6 change output
and each needs a rating round.

## 3. Framing and layout

### 3.1 What is wrong now

"Subject" has five definitions: `focus` (`CropPlanner.swift:51-60`), `mainGroup` (`:23-43`),
`significantPeople` (`:6-8`), the largest salient region (`:119-128`), and `isDetail`
(`PageSearch.swift:682-686`). Crop safety is asked four ways: `facesFit`, `subjectKept`
(`SlotAssignment.swift:47-50`), `fullBleedEligible` (`CropPlanner.swift:132-136`) and
`fillsEdge` (`PageSearch.swift:98-106`). Each new owner note has added one more.

Seen on the sheets:

- r21o c1 and c2 both close on a small beach group floating on paper. The owner asked for zoom.
  The uncommitted `mainGroup` change answers this one photo.
- r21t c2 has four bridges in 13 slides and a paper slide in the middle. On the sheet, at least one
  bridge has a person standing right beside the seam, which reads as a split portrait, not a view.
- c14 c2 opens on a group on paper under a title and ends on a plate on paper.
- proto-1 (mist) has two bridges in eight slides, every slide full, and a dusk closer.

### 3.2 One `Subject` per photo

Computed once when a photo is analysed, stored with its features, read by every check.

| Field | Meaning |
|---|---|
| `kind` | people, thing (plate, drink, detail), or view |
| `core` | the box that must stay whole: the main group's faces and upper bodies; the thing; nil for a view |
| `context` | the box worth keeping when there is room: whole bodies, the table, the horizon |
| `bystanders` | people outside the core: each may stay whole or leave whole, never be cut |
| `keepOut` | x-intervals no slide edge or crop edge may enter (core, bystanders, each with a margin) |
| `readableAt` | the smallest crop scale at which the core's faces reach the readable height |

Sources: Vision faces and bodies as today; grouping in two dimensions and by face size (people
of similar size standing together), not x gaps alone; saliency for things and views; the
screening model's tags for `kind`, with `isDetail` as the fallback. Person segmentation can
tighten `keepOut` later.

Derived, replacing today's functions:

- crop is safe = the window contains `core` and enters no `keepOut` interval (replaces
  `facesFit`, `subjectKept`, salient retention);
- seam is safe = it falls outside every `keepOut` interval (replaces `cutsPerson`,
  `seamCutsPerson`, `subjectCrossesSeam`, the critic's seam test);
- faces readable = the rendered core scale against one threshold (replaces the four).

The crop floor becomes "share of `core` and `context` kept", not share of pixels. A view may
lose more of its edges than a group may.

### 3.3 Ways to show a photo, in order

For each photo the engine lists the ways it can be shown and their cost. The search picks; the
planner is told the best available way for each photo.

1. **Fill**: one slide, core whole, faces readable. Free.
2. **Zoom to the subject**: one slide, cropped to core plus context when the full frame leaves
   the faces too small. Free for people; this is the beach case.
3. **Bridge**: two or three slides. Only for `kind == view`, or people whose `keepOut` leaves a
   clear gap at the seam and whose core sits fully on one slide. Never a thing. Costs against a
   budget of one bridge per four slides (tier 2 beyond it), not a constant two.
4. **Band on paper**: tier 1 cost. Used only when the photo is required and ways 1-3 fail. A
   moment whose only frame needs a band is offered to the planner as such, as today.

Bystanders: when a crop keeps the core, each bystander is either fully in or fully out. The
search may choose either; partly cut is hard-forbidden.

### 3.4 Position rules

- **Cover**: `kind == people`, mark good, core readable at thumbnail size. Soft tier 1, with the
  planner's order as tier 3.
- **Closer**: last slide is a view or a calm frame with visual value at least 4 when the option
  has one; never a band, never a line-up. New row, tier 2, evidence: four owner notes.
- **Distance rhythm**: core scale differs between neighbours when the pool allows. Tier 3,
  research.

## 4. Learning from the owner's ratings

### 4.1 The data, plainly

- 53 marks on 45 distinct option sheets from 13 runs; 20 yes, 18 almost, 15 no. One rater.
- 5 blind A/B pairs.
- 19 marks carry a note or tag. Most notes are about one slide.
- A repeated mark agreed on 2 of 5 sheets. One mark is worth plus or minus a step.
- 26 marks predate edge-to-edge and describe a look the engine no longer makes.
- About 29 rated recomposed options still have a layouts folder under `.ak14-cache/taste`
  (found by folder name; confirm before relying on it).
- Almost all recent runs come from one roll.

That supports checking a scorer. It does not support training one.

### 4.2 Options

| Option | Data it needs | Cost | On device | Verdict |
|---|---|---|---|---|
| Fit rule weights from pairwise preferences (Bradley-Terry / logistic on rule amounts) | about 10 comparisons per free weight; with 4 tiers fixed and 10-15 within-tier weights, 150 or more within-run pairs from 3 or more rolls | minutes on a Mac; output is a small JSON | yes, it is only a weights file | Later. Today use the same pairs as an audit, not a fit. |
| Learned pairwise ranker on option features (boosted trees or a small network) | hundreds to thousands of pairs across many rolls and raters | low compute, high labelling | yes | No. It would memorise one roll. |
| On-device aesthetic or crop model, trained here | thousands of rated photos or crops | days, plus a Core ML pipeline | yes | No training. Use what is already pretrained: Vision's aesthetic score (already at `Ranker.swift:80`), saliency, person segmentation. |
| Per-owner photo head: logistic regression on the Vision feature print, labelled by kept and cut photos | about 200 kept or cut photos; each export gives 10 or so | seconds, on the phone | yes | Medium term. It extends `TasteProfile`'s tallies and is the one place data arrives without asking. |
| Vision model as judge, with owner-rated sheets as few-shot examples | 10-20 rated sheets with notes as examples; the rest held out | one call per candidate sheet, cents per run, through the existing Worker | no (server, like screening and planning) | Yes, first. It is the only option sized for tens of examples, and the owner's notes (flattering faces, weak closer, selection) are things rule amounts do not measure. |

### 4.3 Recommended path

The 2026-11-05 lesson governs every step: a judge counts only for what it gets right on blind
owner ratings it has not seen.

**M0. A dataset.** A new `ak14 taste dataset` writes one row per rated option: run, option,
rating, note, rule amounts from the table, and the sheet path. Add two things to the rate page:
a tap on the slide that is off (stored like `cutsA` / `cutsB` in the A/B file), and A/B pairs as
the default. Slide marks multiply the labels per session by about ten.

**M1. Ranking audit.** `ak14 taste audit` counts within-run pairs the owner ordered (yes over
almost over no) that the engine's score orders the same way, and prints the share. The pair
share has not been computed yet; the critic's mean cost on recent runs is no higher for no than
for yes, so expect it near chance. Every rule change must not lower it. This
uses the data as a test, which it can bear.

**M2. Judge.** Give the vision model the rule statements, 10-20 rated sheets with notes, and one
candidate sheet; ask for yes / almost / no, the slide numbers that are off, and the rule ids
broken. Validate by leaving each run out in turn. Adopt when it orders at least 70% of at least
30 held-out pairs correctly and agrees with the owner's flagged slide more often than not.
Compare candidates in both orders to cancel position bias. Use: rerank the top three or four
finished candidates per option (`ComposerEngine.swift:128-139`), and name the slide to swap.
`ArtDirector.judge` (`ArtDirector.swift:217`) is the natural home. The judge never overrides a
hard rule.

**M3. Fit within-tier weights.** When the dataset holds 150 or more within-run pairs from three
or more rolls: logistic fit on rule amounts, signs fixed, pulled toward the tier defaults,
scored by leaving each run out. Ship the weights as a JSON the table loads. Keep the fit only
if it beats the tier defaults on the audit.

**M4. Personal photo head.** When the profile has 200 kept or cut photos, replace the trait
tallies behind `userSignal` with the regression on feature prints, on the phone.

Stop conditions: if the judge fails M2, keep the audit and the table and collect A/B pairs; do
not fall back to fitting weights on 53 marks.

## 5. Plan

Verification uses only end-to-end checks: the `ak14 taste` loop on stored runs, the CLI
end-to-end suite, an iOS device-target build, and owner ratings. No simulator.

| # | Build | Verify |
|---|---|---|
| 1 | `TasteRules` table with today's numbers; search, critic and contract read it | `ak14 taste review` on runs20 and runs21, then `ak14 taste contract`: layouts byte-identical to r20o, r20w, r21o, r21t; same broken-rule list. Suite three times. |
| 2 | `ak14 taste dataset` and `ak14 taste audit`; slide marks and A/B default on the rate page | End-to-end test runs both commands on a stored review folder; audit prints a baseline share |
| 3 | Remove the double charges and the contradictions (1.3); paper band becomes a cost | Contract on c14, r21o, r21t: no cover-title rule; audit share not lower; device build |
| 4 | `Subject` model; ways-to-show order; bridge budget by length; closer rule | Recompose runs21: no paper slide where a zoom exists, at most one bridge per four slides, last slide a view when the option has one. Sheets beside proto-1. Owner A/B against r21. |
| 5 | Tiers replace weights | Layout diff on stored runs is explained rule by rule; audit share not lower; owner A/B |
| 6 | Judge with few-shot owner ratings | Leave-one-run-out report: 70% of 30 pairs or it is not adopted; cost per run recorded |
| 7 | Weight fit, then the personal photo head | Only when M3 and M4 data thresholds are met |

Order of value: steps 1-3 are cleanup that makes later changes safe. Step 4 is where the owner
will see a difference. Step 6 is the first learning step worth its cost.

## Open questions for the owner

1. Is a paper-band slide ever acceptable, or should a photo that cannot fill or bridge always be
   left out when the post still has five photos?
2. Bridge budget: one per four slides is a guess from one note. A/B pairs at one, two and three
   bridges on the trip roll would settle it.
3. May the rate page ask for the slide that is off? It costs one extra tap per sheet.
