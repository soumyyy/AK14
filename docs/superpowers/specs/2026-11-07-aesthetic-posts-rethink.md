# Aesthetic posts: a rethink

Status: proposal (2026-11-07). No code has changed. Every claim below cites a file or the taste10
review copy (`scratchpad/taste10`, copies of the four stored runs; originals untouched).

## 0. Summary

AK14 composes slides from page skeletons. It does not design posts. The planner tells a story,
and the engine fits photos into imported page geometry. The visual layer that would make the
slides a post was built (grounds, a first-party kit of about 60 procedural pieces, grain, film
edges, a carousel grade, 36 bundled fonts, seam-aware canvas documents), but the template-first path
never uses it. The critic was tuned on top of this output. It can only move a ceiling it cannot
see, so ratings rise from 9 to 10 points and stop at "almost".

The step change has three parts:
1. Stop making floating cards. Every slide is full-bleed, a same-moment pair, a bridge across the
   seam, or a card on an intentional ground.
2. Make each page one event, and make the cover a real cover.
3. Give each option one coherent look (grade, ground, type and finish), driven by its style
   axes. Today the axes do not affect template-first output.

Measure every change with blind owner verdicts, using single-factor A/B pairs and slide-level
marks so each rating session teaches more.

## 1. What the evidence shows

Numbers come from the 9 designed "after" options (70 slides) in taste10, unless stated otherwise.

| Observation | Value | Where |
|---|---|---|
| Slides that are one photo at ≤60% coverage on white or cream | 40 / 70 (57%) | 33 on the six `ak14-landscape-*` cards (0.51–0.60), 7 on `17v28-t56-p0` (0.59) |
| ...of which the `-low` variants at 0.53 coverage | 20 / 70 | `authored-pages.json` |
| Distinct pages used | 17 (6 of them the landscape cards) | catalogue: 196 imported pages + 55 sets + 6 authored |
| Imported pages with a non-white background | 0 / 196 | `designed-pages.json` |
| Seam-crossing pages available / used | 10 / 0 | every direction has `seamless: false` |
| Decoration, sticker, texture or frame elements rendered | 0 | `plans/c*.json` `placement.slide.elements` |
| Slides with grain or a film edge | 0 / 70 | `grain: 0`, `filmEdge: false` everywhere |
| Placed photos with any colour adjustment | 0 / 79 | `CarouselGrade` runs only inside `LayoutResolver.resolve` (`LayoutResolver.swift:70`), not in the placement path |
| Text elements | 21: 18 date captions, 3 titles; 20 in Inter | captions down to 5 pt on a 1080 px canvas |
| Cover title on 0f4392 c1 | 15.6 pt grey, *below* an 18 pt "31 may" | `slides/c1/slide-01.png` |
| Options with a title at all | 3 / 9 (only the live run) | legacy directions have no `titleIdeas` |
| Options whose plans use the current planner (moments, cover candidates) | 3 / 9 | the 3 legacy runs have 0 moments |
| Distinct trips in the eval set | 1 (all four runs come from `IMG/`) | |

Mixed-event pairs the owner rejected, and one pair the owner accepted:

| Slide | Feature-print distance | Capture gap | Vision labels |
|---|---|---|---|
| 6a3c0b c2 s3, wedding stage + lunch hall (rejected) | 0.91 | 5.5 h, same day | sari/clothing vs table/furniture |
| 6d87c2 c1 s6, arcade + banquet (rejected) | 1.51 | 1.6 h | none vs table/furniture |
| 0f4392 c2 s3, two tea-hill shots (accepted) | 0.76 | 16 h, **different days** | plant vs outdoor/land/hill |

Time and look cannot draw event boundaries. The accepted pair spans two days. The rejected pairs
fall on the same day. What separates them is semantic: the setting and the activity. Only a model
that sees the images can supply that reliably. Vision labels are a weak proxy.

## 2. Diagnosis: why the outputs read as templated photo dumps

### 2.1 Planner (Director)
- **Moments are photo lists, not events.** `moments` has a label, ranked photos and a size. No
  field states the setting or activity, and the validator cannot reject a moment that spans the
  wedding stage and the lunch hall. The prompt says "photos that share a page belong to the same
  moment", but that only holds if the moments themselves are honest. The rejected slides came
  from moments the planner (or the legacy fallback) built across events.
- **The story has no structure.** `sequenceIntent` (opener/build/peak/detail/closer) sits on the
  spine, and directions describe intent "never slides". That leaves no explicit beat for the
  hook, the establishing wide shot, the two-pose pair, the detail, the breather or the closer. So
  pacing comes out of the beam search's local scores. Hero and detail never alternate on purpose.
- **Directions describe axes the template-first engine never reads.** `PageSearch` contains no
  reference to `style`, and `composeSet` picks families by page-count fit and forces each option
  into a different family (`ComposerEngine.swift:103–153`). c2 ("quiet, single, airy, no
  decoration") and c3 ("dense, collage, bold overlap, tight") come out as near-identical
  single-photo sequences.
- **Titles are written as poetry.** "Mist, tea, together" and "Out here, together" are abstract
  triads with "together". The prompt asks for titles "grounded in the owner's brief" but gives no
  register. The owner called them cringey.
- **No colour story.** The planner never chooses a look, so each option inherits the raw mix of
  neon arcade, grey mist and beach dusk.

### 2.2 Page library
- **The library is skeletons with the design stripped out.** 196 imported pages, all `#FFFFFF`.
  Page rescue removed any page whose decoration covered more than 12%. In the source app, those
  backgrounds, stickers and type made the pages work. What is left is geometry.
- **Landscapes have nowhere good to go.** A 4:3 photo cannot fill 4:5 above the 0.65 crop floor.
  The library offers six authored cards (0.51–0.60 coverage), and they carry 47% of all slides.
  The two pages the owner accepts for landscapes (stacked same-moment pair `17v28-t147-p11`; seam
  pages) are rarely or never reached. Ten seam pages exist. Seams need `Direction.seamless`, which
  the planner reserves for literal panoramas.
- **Variety collapses.** 17 pages are used out of more than 250. The beam's per-step cost favours
  the safest fit, and the same handful wins every time.
- **Provenance.** Page IDs (`17v28-t*`) and 84 frame PNGs (`manifest.json`: "17V28 team —
  permitted for AK14") come from 17V28 files. The rule for this proposal is "never copy 17V28's
  assets". Nothing below adds to that dependency, and B1 removes it.

### 2.3 Composer scoring
- **The critic cannot see the main defect.** `TasteCritic.Weights.lonelyCoverage = 0.5`, but the
  dominant card is 0.53. Dead space is only flagged below 50%, so 40 slides of floating photos
  cost nothing.
- **It scores structure, never story or look.** It checks dead space, face size, look-alikes,
  monotony and cover coverage. It has no term for event purity, grade consistency, the ground,
  type hierarchy or the cover title. Recalibration can only reweight terms that do not cover what
  the owner complains about.
- **White cards cost a fixed 5.0** (`PageScore.whiteCard`), but the authored landscape cards are
  "authored pages" (+1.0), so the search treats a 0.53 card as a *good* page.
- **Rules interfere with each other.** The baseline takes the planner's cover, so c1 cannot open
  on it. 0f4392 c1 went yes → no → almost largely for that reason (`tasks/todo.md`, composer-4
  notes). Forced unique families push options 2 and 3 into weaker families.

### 2.4 Render look
- **Type.** 20 of 21 text elements are Inter, and the 18 captions are bare dates ("31 may"). The
  creative-studio spec says captions are off by default (§4, Typography). Title size comes from
  the skeleton, so the cover title can render smaller than the date caption. The bundled fonts
  (Fraunces, DM Serif Display, Instrument Serif, Bebas and others) never appear.
- **Colour.** No grade reaches template-first output (0 of 79 photos adjusted). Adjacent slides
  jump from neon blue to misty grey to green with no shared edit.
- **Background.** White and `#F6F1E9` only. Grounds never come from the photos, and no
  paper texture is used.
- **Texture and finish.** Grain, film edge, tape, torn edge and light leak exist as procedural
  first-party assets (`StyleLayer`, `manifest.json`) and never render.
- **Framing.** Rounded-corner photo boxes on white (see 0f4392 c1 s1) read as app UI, not as a
  print, a film frame or a bleed.

### 2.5 Evaluation loop
- Ratings so far: 26 verdicts over 9–10 options on one trip. Three of the four runs bypass the
  current planner. 83% agreement on 19 items is a 95% interval of roughly 60–95%. It cannot rank
  weight changes that move one or two verdicts.
- One verdict per eight-slide sheet hides which slide failed, so most of each rating is lost.
- Absolute yes/almost/no confounds every change made in a round.

## 3. What makes a carousel feel designed (the target)

Principles the engine should encode, each mapped to an owner signal:

1. **Every slide is intentional at thumbnail size.** Full-bleed photos, or bordered cards at
   55–66% on a ground chosen for the photo. No leftover white. (Owner: dislikes white areas and
   floating cards; accepts 55–66% bordered.)
2. **One page, one moment, one event.** Multi-photo pages are call-and-response: two poses, wide
   and close, face and hands. (Owner: likes two poses in sequence; rejects mixed events.)
3. **A cover that is a cover.** The planner's cover photo full-bleed. The title is set large in a
   display face, or there is no title. A small grey caption is never a title. (Owner: titled
   cover with the planner's photo.)
4. **Rhythm.** Hero, then pair or detail, then hero, then a breather. Scale changes every one or
   two slides. A seam bridge early (slide 1→2 or 2→3) pulls the swipe.
5. **One edit.** All photos in an option share a grade and a finish. The look varies between
   options, never within one.
6. **Honest, plain words.** A concrete title in the owner's register ("munnar, may '26",
   "tea country"), or nothing. No dates sprinkled as decoration.
7. **Pace to the photos.** Fewer, stronger slides beat padding. Two strong options beat three
   with one weak.

Rules 1–3 cover nearly every owner complaint on record. Rules 4–6 are what separates a
"yes" from a 17V28-level post.

## 4. The rethink

### 4.1 Planner output: a storyboard, not a direction
Keep one planner call. Replace `moments` with an explicit storyboard (planner v11), still with no
geometry:

```
events:   [{ id, setting, activity, photos[] }]       // every candidate in exactly one event
beats:    [{ intent: hook|establish|people|pair|detail|breath|bridge|closer,
             event, photos: ranked[1-6], mustInclude[] }]
look:     { grade: natural|warm-film|soft-matte|cool-clean|mono-accent, ground: photo|paper|dark|light,
            finish: none|grain|film-edge|scrapbook }   // per direction, from the style axes
title:    { voice: none|label|line, text?: ≤32 chars }
```

- `events` makes event purity enforceable. `PlanValidator` rejects a beat that spans events, and
  `PageSearch` makes a cross-event page a hard constraint, not a cost. This is the one hard rule
  the proposal adds. The owner's lesson against hard rules was about *aesthetic* grouping by time.
  Event identity is a fact about the photos, not a style.
- `beats` lets the engine map intent to page shape: `pair` → two-slot same-moment page,
  `bridge` → seam page, `breath` → single photo with negative space for the title or a line,
  `detail` → small-scale trio. The engine still chooses pages, crops and the slide count.
- `look` and `title.voice` replace the axes that do not render. Overlap and rotation are dropped
  unless a page family actually uses them (see 4.3).
- Title rules in the prompt: lowercase allowed. Use concrete nouns from the brief, a place word
  or a month. No triads, no "together/memories/vibes/moments", no punctuation poetry. `none` is a
  first-class answer. The validator rejects titles that match a banned-pattern list.
- No named concept types: `look` is a set of axis values, every option draws from the same pool,
  and no option is "the safe one".

### 4.2 Page grammar: from skeletons to designed pages
Replace "196 white skeletons + 6 cards" with a small first-party **house grammar**: about 40
parametric pages, each designed with its ground, type slot and finish slot. Shapes:
- **bleed**: one photo at 100%. Portrait, or landscape cropped at ≥0.65 with faces safe.
- **pair-stack**: two same-moment landscapes stacked full-bleed (the owner accepted this).
- **pair-split**: two portraits side by side with a hairline gutter.
- **bridge**: one landscape across two slides (a 4:3 photo across two 4:5 slides is a 1.6 aspect,
  about 17% crop). It also works as a hook from cover to slide 2.
- **card-on-ground**: one photo at 58–66% on a ground sampled from that photo's palette (CIELAB
  from `ColorProfile`, desaturated and darkened), or on a blurred, dimmed copy of the photo
  (`Fill.photo(blur, dim)` already exists).
- **detail-trio**: three detail shots from one moment.
- **title-cover** variants: bleed + large display title placed by the existing contrast check,
  and bleed + bottom band.

Each page declares which `look.finish` it accepts (film edge, tape, torn edge, instant frame,
grain), using the existing first-party procedural kit. Pages are data in a new
`house-pages.json`. The 17V28-derived files stay loadable for stored runs but stop being the
default vocabulary.

### 4.3 Composer: compose a look, then the pages
- `composeSet` chooses each option's **look** from the direction (grade, ground, finish, type
  pair). Then it runs `PageSearch` over the house grammar with that look, and with beats as the
  step unit.
- Options are made distinct by look and beat structure, not by forced family. The overlap
  penalty on photos stays.
- `CarouselGrade` moves into the placement path. Beyond the median pull, the chosen `grade`
  applies one shared tone curve to every photo in the option, keeping skin tones natural.
- The critic keeps only safety floors: faces cut, faces too small, near-duplicates adjacent, and
  cross-event (now impossible). Preference moves to a learned scorer (4.4).

### 4.4 Judge and taste data
- **Slide-level marks** on `rate.html`: tap a slide to mark it *love* or *cut*, with an optional
  reason chip (wrong-event, floating, crop, boring, text). This yields about 8× the labels per
  sheet.
- **Pairwise A/B mode**: two renders of the same run and option that differ in *one* factor (for
  example card-on-white vs card-on-ground), shown in random order: "which would you post?" Ten
  clicks answer a design question causally, where an absolute round confounds every change.
- **A learned preference scorer** in Core: a Bradley–Terry / logistic model over about 12
  interpretable features (coverage per slide, ground type, event purity, cover title presence and
  size, grade spread across slides, scale rhythm, face size, seam use, slide count). It is fitted
  offline by `ak14 taste fit` from pairwise and slide marks, and its coefficients are stored in a
  JSON file. It is deterministic at runtime and replaces hand-set weights in the rerank.
- **A vision-model judge** (bold bet, paid, opt-in). It sees a sheet and returns pairwise
  preferences, with few-shot examples of the owner's verdicts. It ships only if it agrees with
  held-out owner pairs at ≥80% on ≥30 pairs. It ranks top-K candidates and is never ground truth.
- **Cheap data growth:**
  - 3–5 new occasions from the owner's own photos (a dinner, a city day, a birthday). Analysis
    is local and free. Each planner call costs about $0.005 and needs the owner's go-ahead.
    After that, `rerender --recompose` is free forever.
  - The owner's own past Instagram carousels as reference sheets. Use them for the judge's
    few-shot examples and for the owner's own A/B "ours vs yours" comparisons. They are
    references, never assets.
  - On-device edits (`InteractionLog`) as implicit labels: a replaced photo, a removed slide, or
    a changed background is a "cut" mark.

### 4.5 Drop
- The six `ak14-landscape-*` cards, in particular the 0.51–0.53 variants. They are 47% of slides
  and the owner's main complaint.
- Date captions by default. Keep dates only inside a `film` finish as a date stamp.
- The style axes `overlap`, `rotation` and `whitespace` as planner outputs, until a page family
  renders them. They create the false impression that options differ.
- Forced unique families per option, and the baseline-takes-the-planner-cover rule.
- Hand-tuning `TasteCritic` weights as the taste model. Keep it as a safety floor only.
- Three options when only two are strong. Already in the prompt; enforce it in `composeSet` by
  dropping an option whose scorer value falls well below the best.

## 5. Prioritised plan

Ordered by expected impact on blind owner verdicts. "Measure" always means blind owner verdicts
via `ak14 taste review` + `rate.html` on *copies* of stored runs. Single-factor items use the new
pairwise mode once it exists (Q1). Before that, they use before/after sheets. Points = yes 2,
almost 1, no 0. Tests are E2E only, in `Tests/CLITests`. No simulator; iOS checks run on the
physical iPhone.

### Quick wins (1–2 days each, deterministic, no model calls)

**Q1. Pairwise and slide-level rating (do first, in parallel with Q2)**
- Touches `Sources/CLI/TasteRatePage.swift` and `TasteCommand.swift`: new `taste ab <runDir>
  --factor <name>` writes paired renders, and `verdicts.json` gains `pairs[]` and `slideMarks[]`.
- Measure: none directly. This is the instrument. Success means one owner session yields ≥60
  slide marks and ≥10 pairs.
- E2E: `taste ab` on a fixture run writes two sheets per pair with randomised sides, and import
  round-trips marks.
- Risk: owner fatigue. Keep sessions at 10 pairs or fewer, plus marks on the sheets already being
  rated.

**Q2. No floating cards: ground, pair, bridge, then card**
- Touches `Sources/Render/Resources/StylePacks/authored-pages.json`: retire `-low` and the 0.51
  variant, and add `pair-stack`, `bridge` and `card-on-ground` pages (first-party geometry).
  `PageSearch.swift`/`PageScore.swift`: landscape routing order is same-moment pair-stack,
  bridge (allowed without `Direction.seamless` when both halves pass the face and seam rules),
  bleed at ≥0.65, then card ≥0.58 on a ground. `DocumentRenderer.swift`: a palette-derived hex
  ground or a blurred-photo fill, chosen per option. `TasteCritic.swift`: `lonelyCoverage`
  0.5 → 0.58, so the critic sees the defect.
- Measure: pairwise A/B on the 4 runs (white card vs this change, same photos). Ship if the owner
  prefers the new version in ≥8 of 10 pairs. Then a full before/after round, with a target of no
  "dead-space"/white-area notes and points ≥12 on the 8 rated options.
- E2E: no single-photo slide below 0.58 coverage when the fixture has a pair-stack or bridge
  alternative. A bridge never cuts a face at the seam. Rerender stays byte-identical.
- Risk: bridges can split a person at the seam (existing seam rule). Palette grounds can look
  muddy (clamp L* and chroma; test dark and light grounds as separate A/B factors).

**Q3. Cover and type pass**
- Touches `TemplateVocabulary.addCoverTitleIfNeeded` and `Sources/Render/RecipeTypography.swift`
  / `Fonts.swift`: cover title cap height ≥7% of slide height in a display face (pairs: Fraunces
  + Inter, Instrument Serif + Inter, Bebas + Inter, DM Serif + Inter, chosen by look). The title
  sits on the photo via the contrast check, with a soft scrim only when needed. Date captions are
  off unless the finish is `film` (date stamp). No title is better than a small one: below the
  minimum size, drop it.
- Measure: A/B on 0f4392 (the only run with titles): current cover vs new cover, three pairs.
  Then the full round. Cover complaints should disappear from notes.
- E2E: the cover title never renders smaller than any other text, and no date captions appear by
  default.
- Risk: a large title over a busy photo. The contrast check plus a scrim fallback covers it, and
  "no title" remains valid.

**Q4. One edit per option**
- Touches `PageSearch.materialize` (apply `CarouselGrade.adjustments` to placed photos, as the
  legacy path does) and `CarouselGrade.swift` (stronger pull for outliers such as neon indoor
  shots, with skin tones protected).
- Measure: A/B graded vs ungraded on the 4 runs. Ship at ≥7/10 pairs preferred.
- E2E: placed photos in a non-baseline option carry adjustments when the run has ≥3 colour
  profiles. Preview and export stay identical.
- Risk: legacy features (`vision-2`) lack `ColorProfile`, so the grade is a no-op there. Either
  re-analyse copies (local, free) or measure on 0f4392 only.

**Q5. Remove rules that cost "yes" verdicts**
- Touches `ComposerEngine.composeSet`: the baseline picks a cover other than the planner's (the
  baseline is a control), and families are no longer forced unique. Options must instead differ
  by look (Q4/M2) or by ≥3 different slides.
- Measure: 0f4392 c1 should return to "yes".
- E2E: c1 opens on the planner's cover when it is not flagged.
- Risk: the baseline gets a weaker cover. Acceptable, because it is a control.

**Q6. Event purity guard on stored runs (try it; keep only if the data supports it)**
- Touches `PageSearch.swift`: a multi-photo page whose photos share no top-5 Vision scene label
  group and disagree on indoor/outdoor pays a large cost.
- Measure: first offline. The rule must flag both rejected slides (6a3c0b c2 s3, 6d87c2 c1 s6)
  and *none* of the owner-accepted multi-photo slides. If it fails, skip it and rely on M1.
- Risk: Vision labels are sparse (the arcade photo has none). That is exactly why M1 exists.

### Medium (about 1 week each)

**M1. Planner v11 storyboard: events, beats, look, title voice**
- Touches `Sources/Director/Resources/Prompts/planner.system.md`, the schema and decoder in
  `ArtDirector.swift`, `Core/Plan/PlanValidator.swift` (one event per beat; title banned
  patterns), `PageSearch` (beats as steps; cross-event pages infeasible), and
  `Worker`/`StyleConfigClient` (additive fields only; keep `configVersion` 1 per lessons).
- Measure: needs live runs (paid, owner go-ahead). Run 0f4392's source and 2–3 new occasions
  with v10 and v11 from the same triage, and rate blind. Targets: zero wrong-event notes, zero
  cringey-title notes, and yes-rate up ≥20 points.
- E2E: a fake-model storyboard with a beat spanning two events is repaired or rejected. Legacy
  plans still decode and replay.
- Risk: longer output and latency. The planner may over-split events (one photo each). Mitigate
  with a soft minimum of 2 photos per event when the pool allows it.

**M2. Style axes become a look**
- Touches `Core/Plan` (`StyleVector` → `look`, with legacy mapping), `ComposerEngine` (look
  selection), `DocumentRenderer`/`StyleLayer` (finish: grain, film edge, tape, instant frame,
  paper ground from the first-party kit), and `RecipeTypography` (type pair per look).
- Measure: pairwise between options of the same run should show the owner preferring *different*
  options on different runs (no single look always wins). Absolute: every option ≥ almost.
- E2E: two directions with different looks render different grounds/finishes. `decoration:
  none` renders no kit element.
- Risk: decoration reads as gimmicky. Finishes are opt-in per look, and A/B each finish against
  `none` before it enters the pool.

**M3. Learned preference scorer**
- Touches a new `Core/Taste/PreferenceModel.swift` (features + coefficients JSON), `TasteCritic`
  (safety floors only), `ComposerEngine` rerank, and `TasteCommand` (`taste fit`, `taste eval`
  with leave-one-run-out accuracy).
- Measure: held-out pairwise accuracy ≥75% on the newest run and on new occasions before it
  replaces the hand weights. After that, owner points must not drop on a full round.
- E2E: the scorer is deterministic, `taste fit` on fixture marks reproduces stored coefficients,
  and the rerank honours the coefficients.
- Risk: too little data. Hold this until Q1 has collected about 100 pairs and slide marks.

**M4. Rhythm and the swipe hook**
- Touches `PageSearch` state (last two scales, not just roles), house pages with a `bridge`
  variant for slide 1→2, and `PageScore` (reward for scale change, penalty for three same-scale
  slides in a row).
- Measure: A/B "bridge hook" vs "no hook" on 4 runs. Slide marks on slide 2 should shift toward
  *love*.
- Risk: a bridge on the cover can weaken the cover title area. Test both a hook at 1→2 and at
  2→3.

### Bold bets (2–4 weeks each)

**B1. First-party house page library (replaces the 17V28-derived catalogue as the default)**
- Touches a new `Sources/Render/Resources/StylePacks/house-pages.json` (about 40 parametric
  pages, see 4.2), the importer stays for legacy replay only, `PageSearch.candidateFamilies`
  (families become looks), and the iOS editor (house pages are editable like any other).
- Measure: a full blind round on all runs plus new occasions. Target ≥70% yes. Pairwise house vs
  catalogue on the same photos, ≥70% preferred.
- Risk: authoring time and taste. Draft pages from Q2/M2 winners only, and contact-sheet each
  page with real photos before it enters the pool. It also removes the provenance question.

**B2. Vision judge, gated**
- Touches `Director` (judge prompt, pairwise), `ComposerEngine` (judge ranks the top-K finished
  candidates per option, off by default), and `TasteCommand` (`taste judge-eval`).
- Measure: agreement with held-out owner pairs ≥80% on ≥30 pairs, re-checked every round. Off by
  default until it passes.
- Risk: cost and latency on device. It must keep the Worker cost caps, and it can drift from the
  owner. This repeats the lesson that "a critic judged by its author proves nothing": the judge
  is checked only against owner pairs.

**B3. Whole-carousel canvas composer**
- Touches `Core/Compose` (beam over canvas segments with seams instead of pages) and
  `CanvasDocument` (already seam-aware).
- Measure: owner pairwise vs B1 output on the same storyboard.
- Risk: complexity and latency (p95 ≤1.5 s on device). Pursue only if B1 still tops out at
  "almost" with seam-related notes.

## 6. Measurement protocol (applies to every item)
- **Ground truth:** blind owner verdicts only. Claude's self-ratings and the critic are never
  evidence (`tasks/lessons.md`, 2026-11-05).
- **Eval set:** the 4 stored runs (copies only), weighted toward 0f4392, plus new occasions as
  they arrive. Every third round, hold one occasion out of any fitting.
- **Per change:** first a pairwise A/B on that factor (ship at ≥70% preferred over ≥10 pairs).
  Then a full absolute round every 2–3 shipped changes, to check the factors combine.
- **Report:** points, yes-rate, pairwise win rate, slide *cut* rate and the notes, in
  `tasks/todo.md` under Taste loop.
- **Stop rule:** a change that fails its A/B is reverted, not reweighted.

## 7. The first change
Q2, no floating cards. Q1 should land in the same two days so Q2 can be measured pairwise.

Q2 touches 57% of designed slides. It addresses the owner's most repeated complaint (white areas,
small photos on cream). It needs no model calls, it is fully deterministic on copies of stored
runs, and it can be A/B-tested slide for slide. Every later layer (look, type, scorer) builds on
pages that are already full.
