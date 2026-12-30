# AK14 — Todo

Plan: `docs/superpowers/plans/2026-09-26-m1-harness-analyzer-report.md`
Spec: `docs/superpowers/specs/2026-09-26-ak14-phase0-design.md`

## M1 — Harness, analyzer, report
- [x] 1. Package scaffold and Core models
- [x] 2. Aspect inference and concurrent map
- [x] 3. Run store, manifest, analysis cache
- [x] 4. Folder ingest (hashing, metadata, skip reasons)
- [x] 5. Thumbnailer
- [x] 6. Vision analyzer
- [x] 7. HTML report builder
- [x] 8. CLI arguments and entry point
- [x] 9. Run pipeline, report rebuild, end-to-end test
- [x] 10. Exit demo on real `IMG/` (458 photos, 42 videos skipped)

## Later milestones
- [x] M2 — Clustering, junk filter, candidate reduction
- [x] M3 — Triage + planner (Plain first), GPT-6 Luna
- [x] M4 — Layout resolver + renderer
- [x] M5 — Studio (Mac app)
- [x] M6 — Study readiness

## Review — M1 (2026-09-26)
- Testing: per the user, no unit tests. Four e2e tests in `Tests/CLITests/PipelineTests.swift` (mixed folder, symlink + recursive + aspect override, video-only, missing folder), all passing.
- Real run on `IMG/`: 458 photos, 42 skipped (all video), 0 warnings, 0 absolute paths in the report.
  - Cold run 28 s (ingest 3.8 s, thumbnails 12.8 s, analysis 10.8 s). Warm run 3.6 s with 458/458 cache hits and the same input digest.
  - 294 portrait / 164 landscape (64% portrait), so aspect inferred as 4:5.
  - 77 photos with no camera metadata (received/forwarded), 80 with no GPS, 2 with an assumed time zone, 0 exact duplicates.
  - 249 photos with faces, 13 flagged utility. Aesthetic score median 0.53 (range -0.86 to 0.78).
- `ak14 report <run>` rebuilds a byte-identical report. Thumbnails of EXIF-rotated HEICs come out upright.

## Review — M2 + M3 (2026-09-26)
- Plan: `docs/superpowers/plans/2026-09-26-m2-m3-reduction-and-director.md`.
- E2E tests: 14 passing.
  - Reduction: bursts cluster, black frames are rejected.
  - Director (fake model): happy path, repair, fallback when every call fails, 429 retry, tiny folder.
  - Rerender produces byte-identical PNGs.
  - M1 suite still passes.
- Clustering calibrated on IMG/: feature-print distance ≤0.10 = burst duplicate, ≤0.30 = same moment reframed, ~0.35 = different pose, random pairs ≈1.0.
- Real run on IMG/:
  - 458 photos → 191 distinct moments (79 shot groups, 16 near-duplicate bursts; largest cluster has 19 frames).
  - 0 junk rejects, 32 penalized.
  - 60 shortlisted (48 by rank, 12 exploration) → 35 in the planning pool → 10–12 in the spine.
- Live GPT-6 Luna:
  - First run needed triage + planner + 1 repair ($0.0065, 77 s).
  - After deriving Plain from the spine in code, it needs 2 calls ($0.0049).
  - All three concepts valid; Designed and Wildcard are distinct (different cover, primitive mix, density, decoration).
- Plain Dump slides render face-safe. Hero slides use a paper background.
- To watch: the triage prompt's emotional scoring against conventional-aesthetic bias, which needs your own picks to evaluate.

### M2+M3 review fixes (all 11 findings)
- Old runs reopen: tolerant decoding for manifest and photo metadata.
- A flagged face is never the cover: spine cover checked, first unflagged photo moved to the front, fallback spine included.
- Local outlier face-quality flags (≤0.05 on 1–2-face photos) are shown to the planner.
- Repair/retry keeps the best result: spine validity first, then the number of valid concepts, then issue count.
- A failed first planner call is still retried.
- Failed calls record billed usage, retries and latency, and are written to `llm/`.
- `.env` with Windows line endings is read.
- `--slides` is enforced.
- An invalid spine makes Designed and Wildcard unavailable.
- One bad photo only loses its own slide; rerender stages into a temp folder and swaps.
- The report shows the post-junk representative.
- Undated photos share one time bin.
- Rulings:
  - Face-quality flag threshold is 0.05 on 1–2-face photos, not 0.15. Real data has a median of 0.14, so 0.15 flagged a third of the shortlist. Cost if wrong: a borderline blink could still become the cover, but model triage still flags blinks.
  - Diversity passes with 3+ structural differences and a different cover, regardless of photo overlap. Cost if wrong: concepts could share most photos, but structure still differs.
  - The API timeout drops from 240 s to 180 s.
- Deferred minor: task cancellation is not propagated during retry backoff.

## Review — M4 (2026-09-26)
- `LayoutResolver` (Core, seeded, deterministic): all 6 primitives, face-safe crops, face-aware inset corners and pair overlap, overlap-cluster search (24 placements × 3 scales) for ≥55% visibility and uncovered faces, tape/grain/paper/film-edge placement, DSEG7 date stamps.
- `CarouselRenderer` (Render): procedural style layer, bundled OFL font, per-slide failure isolation. It replaces `PlainRenderer`.
- Every concept renders to `slides/<concept>/` with layouts in `layouts/<concept>/`.
- `rerender --source <folder> [--seed HEX]` re-renders all concepts atomically, with no model calls.
- E2E: 22 tests passing, covering rendered counts, bounds, visibility/face constraints, byte-identical rerender, seed change, undated stamps and location-stamp omission.
- Real run on IMG/: 2 calls, $0.0046, render 2.6 s for 23 slides.
- Fixed after visual review: landscape heroes now crop toward square (face-safe) instead of floating small; the paper texture is smoothed and subtler.
- Rulings:
  - Location stamps are omitted: they would need a network geocoder, which Phase 0 privacy excludes.
  - Core uses CryptoKit for seed hashing (not an imaging framework).
  - Decorations are procedural instead of downloaded assets, so there are no licensing issues.

### M4 review fixes (all 9 findings)
- The date stamp's year tick is drawn as a path (DSEG7 has no apostrophe glyph, so no system-font fallback).
- Stamps use the camera's own wall-clock date (`localDateTime`), so they're machine-independent. Older runs fall back to UTC.
- Film-edge bands are reserved before layout: margins, full-bleed and inset frames, and stamps all stay clear.
- A full-bleed crop that would cut faces becomes a whole-photo hero, with a warning. Landscape heroes crop to square only when faces fit.
- Crops are re-clamped after anchor shift and tight zoom so faces stay in.
- A slide with no usable photos renders empty with a warning, instead of crashing.
- The date stamp avoids other photos, not just faces.
- Rerender swaps slides and layouts together, with rollback.
- Overlap coverage is measured on a grid, so there's no double counting.
- E2E: 24 tests passing.
- Deferred minor: overlap and face checks use unrotated boxes (at most ±2°, about 15 px).

## Review — M5 (2026-09-26)
- `PlanEditor` (Core): reorder, swap, remove. Removing a slide's last photo drops the slide (no padding); a photo-count mismatch downgrades the primitive; Plain stays one photo per slide.
- `Session` target:
  - `ConceptRendering` moved here from CLI.
  - `RunSession`: open, SHA-verified source folder, edits in `edits/`, reroll with a new layout seed, export of ordered PNGs, share logging.
  - `InteractionLog`: append-only `interaction-events.jsonl`, with no paths or free text.
- `Studio` (SwiftUI, `swift run Studio`):
  - run picker; three concept columns with Use this / Reroll layout / Export… / Share (NSSharingServicePicker, logs the chosen service)
  - slide inspector with move earlier/later, Swap (similar shots first) and Remove
  - the source folder is remembered in app preferences, never in the run directory
- Verification:
  - 27 e2e tests passing, including Session edits, originals untouched, event order, export, invalid edits and a changed source.
  - Snapshot mode (`AK14_STUDIO_SNAPSHOT`) rendered the real run's board off-screen: columns, slides, selection and inspector all render. Text isn't captured by off-screen caching, and a window screenshot needs Screen Recording permission, so the labels still need a check by eye with `swift run Studio`.

### M5 review fixes (all 11 findings)
- report.html now shows Studio edits (edited strips and the change against the original) and the full interaction event log. `ReportCommand` moved to `Session.RunReport`, and it's rebuilt after every Studio operation.
- Mutating operations are serialized in `RunSession`. Studio refuses a new edit while one is running and disables edit buttons. Selection follows a move only after it succeeds.
- Each edit renders into a private staging folder, and `edits/<concept>/` (plan, seed, slides, layouts) is swapped in with one rename. Memory is updated last; a failed reroll leaves everything unchanged.
- Export clears any earlier export of the same concept in the folder, and refuses to export zero slides.
- Swapped-in photos are hash-verified. Source verification runs off the main thread and explains why a remembered folder was rejected.
- Select and Share log without needing a source folder.
- Events: `slide_reordered` carries the moved photos, and `cover_changed` is logged when the cover changes.
- Slide images are cached and only reloaded after a render.
- E2E: 31 tests passing.

## Review — M6 (2026-09-26)
- `ak14 run --study-code P07`: the code is validated as pseudonymous. The provider disclosure and a consent prompt come before any model call (`--yes` for scripted runs), and consent is recorded in the manifest. Without consent, nothing is sent.
- Interrupted runs: the manifest is written early, and runs without `completedAt` are shown as incomplete and never counted. A re-run reuses the local cache.
- `ak14 followup`: structured day-7 answers, no URLs or free text.
- `ak14 study summary`: the pre-registered bar (≥50% minimum at the 30% rule, with 20%/40% sensitivity; ≥33% posted within 7 days), picks, edit burden, repeat demand, cost and latency. Writes .md and .json.
- `ak14 delete --purge-cache`: removes the run and any cache entries no other run uses.
- `ak14 versions`: the version list frozen into `docs/study/protocol.md`.
- Docs: `docs/study/protocol.md`, `consent.md`, `operator-guide.md`.
- E2E: 34 tests passing, plus an opt-in operator dry-run test.
- Dry run on IMG/ as DRY01:
  - live run: 2 calls, $0.0045
  - Studio-equivalent edits (reorder, swap, reroll), select, export (8 slides)
  - follow-up, then summary: met both bars at n=1
  - report shows the events; 0 absolute paths
  - delete kept the shared cache that older runs use
- Open item for you: verify OpenAI's current API data-retention terms before recruiting (protocol §Privacy).

### M6 review fixes (all 10 findings)
- A study run must be completed, consented and have concepts. No-consent or failed runs are reported separately and never count as the study run or repeat demand.
- The model gets "a personal event" and a day count only, never the folder name (which could contain a code or a name) or calendar dates.
- `ak14 delete` refuses anything that isn't a single run. `ak14 delete --study-code` removes all of a participant's runs, including interrupted ones. `input-index.json` is written early so their cache can be purged.
- Follow-up records `--posted-days`. Posted within 7 days requires days 0–7 and a hand-off of the selected concept.
- Metrics score the plan snapshotted at hand-off (`handoffs/`). A reroll counts only if it came before the hand-off.
- Share is logged only on `didShareItems`, not when a service is picked.
- Follow-ups are read across all of a participant's runs.
- The median is correct for even counts. Unknown metrics count as not successful.
- E2E: 39 tests passing.

## Engine fixes from the selection/framing/placement audit (2026-09-26)
Audit: Cursor/GPT-5.6 Sol, findings verified against runs/20260926-050016-e91f0c. Future audits use Claude only.
1. Hero hierarchy: the model used importance 1 for heroes, so supporting photos got the big frame. The hero role is now authoritative, and the schema and prompt define 3 = most prominent. Live check: the hero is dominant on 4/4 two-photo slides.
2. Planner sees every candidate: it got images for 24 of 35, and every pick came from those 24. Now all 35 are sent (about +$0.0002). The live spine now includes pool position 28.
3. Crops protect people, not just faces: significant people (≥20% of height) may lose at most 12% of their width per side, must keep their head, and must keep 60% of their height. Otherwise the photo is shown whole where the slide has a background; full-bleed falls back to a whole-photo hero. Live check: the outstretched arms in Plain slide 1 are kept.
6. Photos triaged ≤1/5 (and not flagged useful) stay out of the planning pool when enough others remain. Live check: 0 weak photos in the pool.
- Seen during verification: two-photo slides use fixed box shapes, so a landscape hero shown whole floats small. This feeds into #5.

## #5 Placement engine (2026-09-26)
Principle (user): every concept must be postable and aesthetic. Wildcard is bolder in character, never lower in quality.
- [x] Composer: each multi-photo and single-photo primitive generates candidate arrangements (variants), whose box shapes follow the photo aspect (exact, or 35% toward square)
- [x] Score: crop loss, people safety, overlap/face safety, hero share (pair/inset ≥1.6×, cluster ≥1.25×), density target (quiet/balanced/dense), balance, carousel rhythm (no same family twice in a row)
- [x] Choose among the near-best candidates by seed (deterministic, not templated)
- [x] Clusters: several anchor sets plus mirrors, the hero 1.2× larger, and size set by density
- [x] Slide `variant` and `metrics` (coverage, heroShare, maxCropLoss) in layouts and the report
- [x] Prompt: Wildcard is "bold, not chaotic", and every slide must be postable on its own
- [x] E2E updated. Rerender the latest IMG run (no model cost), inspect montages, compare metrics before and after
- [x] Folded into the composer engine work below (reviewed together)
- Live rerender of runs/20260926-081711-fee7af (no model cost), layout-1 → layout-2:
  - largest crop on framed slides: 55% → 10% (Designed), 55% → 18% (Wildcard)
  - hero share: Designed 1.38× → 1.7×+; Wildcard cluster hero 0.6× → 1.2×
  - two-photo slides: stacked, aspect-matched boxes (the landscape hero no longer floats small)
  - average coverage on framed slides is about 50% (was 56%, but that was from 55% crops). The remaining whitespace is landscape group shots that can't be cropped without cutting people.
  - consecutive repeated arrangements: 0
- E2E: 40 tests passing (new: composer hierarchy, crop, coverage and rhythm)

## Composer engine: open directions instead of Plain/Designed/Wildcard (2026-09-26)
Owner decisions: no fixed concept types; the model decides 2-5 directions; a photos-only baseline is shown unlabeled as a control; the model provides the story and directions, and a deterministic composer engine builds the carousels. Spec: docs/superpowers/specs/2026-09-26-composer-engine-design.md (drafted by Codex/Luna).
- [x] Core: `Direction` + `StyleVector` (density, overlap, grouping, decoration, rotation, whitespace); `CarouselPlan` identified by id, with legacy decoding
- [x] `ComposerEngine`: DP grouping (scene time limit ≤6 h, keep-together, emphasis, cover alone), primitive and intent assignment, decoration budget, whole-carousel scoring through the layout engine, seeded near-best pick
- [x] Set level: pairwise diversity with local remedies (other cover, other seeds, one axis nudge, drop if more than 2 remain); seeded presentation order with the baseline shuffled in
- [x] Director: planner prompt v3 plus schema (directions 2-5); invalid directions dropped individually; mutation call removed
- [x] Session/Studio: ids everywhere; neutral "Option N" columns; operator-only details toggle; reroll recomposes without a model call
- [x] Study: any selected option counts; baseline-picked rate and picked-style distribution; reroll ordering by log position (fixes a same-second timestamp bug)
- [x] `ak14 rerender --recompose`: re-runs the engine on stored directions (free iteration)
- [x] E2E: 45 passing (new: 2 and 5 directions with axis budgets, a partial invalid direction, determinism, legacy runs, recompose ids and slide limit)
- [x] Live IMG run 20260926-090257-b0667b: model chose 2 directions (style distance 0.83, distinct), $0.0048
- [x] Claude review: all 5 findings fixed
  1. `--recompose` renumbered ids: it now replays each plan under its own id
  2. remedied plans were not reproducible: `compositionSeed` is stored per plan; recompose skips carousels with edits or hand-offs and rewrites plans/<id>.json
  3. `--slides` was lost after the run: `requestedSlides` is persisted and used by Studio reroll and recompose
  4. export names revealed the baseline: files are named `ak14-option<N>-NN.png` by position
  5. the decoration budget could exceed its cap: the budget is floored, and there's no paper on insets
  - also: directions must differ from the baseline (style distance ≥2 axes counts as a structural difference; the prompt asks for a cover other than the spine's); an empty direction list no longer discards a valid spine
- [x] Live IMG runs 20260926-091442-547052 and 20260926-091727-6a3c0b: every direction has its own cover, all pairs are distinct, largest crop ≤40% (baseline) and ≤18% (directions), $0.0054
- [x] Merged to main and pushed

## Grouping by aesthetics, not time (2026-09-26)
Owner: "photos should be grouped based on aesthetic; don't make such hard constraints."
- [x] Removed the capture-time rule (the 6 h limit) and every other hard grouping rule. Cover-alone and emphasis-alone are now soft costs. The only hard limit left is the user's requested slide count.
- [x] Analyzer vision-3 adds `ColorProfile` (CIELAB mean, saturation, warmth, contrast)
- [x] Pairwise disharmony drives grouping: colour ΔE, warmth, saturation, contrast, brightness, people vs scenery, shared scene labels, shape
- [x] Live IMG run 20260926-094318-6d87c2 ($0.0044): pairs form across days on look (e.g. two misty grey shots from May 29 and 31); after weighting brightness more, the neon night ride no longer pairs with a daylight garden
- [x] E2E: 45 passing

## Imported sets inside the layout engine (2026-09-27)
Owner: the model and the engine should learn from the 104 imported templates, and that knowledge should upgrade the existing layout engine rather than add a second pipeline.
- [x] Planner v9 describes the page grammar in words (mostly white, one large photo, smaller photos as rhythm, a seam only for one continuous moment, photos on a page are the same moment). No template ids or coordinates.
- [x] `LayoutResolver` takes those sets as optional vocabulary. Each set has a job read from its slots (one photo, a subject with notes, a pair, a gathering, or a photo that continues across a slide). The photos pick that job. Layouts are not scored against each other. A crop that would cut a face refuses that layout and the slide stays on the six primitives.
- [x] The photos-only baseline does not use the vocabulary. There is no `local-designed` option, and a set does not change the carousel's aspect.
- [x] Noted in the template spec and plan, the composer spec, the creative-studio spec, the grammar note, and the implementation sheet.
- Frames, stickers, and more editor work wait until placement on one occasion is something the owner would post.

## Coherent generation and direct editing (2026-09-27)
Spec: docs/superpowers/specs/2026-09-27-coherent-design-editing.md. Codex (Luna) ran three workers until its usage limit hit at 16:41; Claude finished the integration.
- [x] Generation: template matching reads intended hierarchy/grouping; seams need `Direction.seamless`; vocabulary shared by composition, judging and final resolution (Luna)
- [x] Rendering: one `DocumentRenderer.renderSlide` for preview and export; template provenance, hex backgrounds, tape/stamp/grain/film edge kept through edits (Luna)
- [x] Template pages now carry coverage/crop metrics (they were scored +2 per slide for missing metrics, which quietly worked against templates)
- [x] Clean policy: a multi-photo group no template can host is split back into single slides, instead of falling back to an inset or collage
- [x] Legacy parity test scoped to bridge conversions; template options must render every slide natively
- [x] iOS: inline editing on the options screen (the Edit sheet is gone); Save and Share record the exact exported revision through the model's bookkeeping; the success alert and haptic are back
- [x] Package tests: 105 passing
- [x] iOS UI tests: 3/3 pass (fixed accessibility container overrides; removed an outdated "Keep my order" check on review)
- [x] Template variety (Cursor Luna): seeded choice among near-best fits, no reuse within a carousel
- [x] Gesture editing (Cursor Luna): drag/pinch/rotate, double-tap crop, thumbnail replace. Claude fixed a tap-shrinks-full-bleed bug and removed dead code
- [x] Director latency (Cursor Luna): output caps and parallel thumbnails (0-5 s). Analysis in docs/reviews/2026-09-27-director-latency.md
- [x] Carousel grade (Composer 2.5): subtle pull toward the set's centre, shared filter for both renderers. Claude fixed an inverted warmth sign
- [x] Package tests: 110 pass (a brittle hard-coded "c1" test now follows the surviving direction)
- [ ] Planner speed A/B on IMG (reasoning low / detail low): latency plus a visual review
- [ ] iPhone screenshot review, then install on the phone

## Template-first engine (2026-09-29/30)
Spec: docs/superpowers/specs/2026-09-29-template-first-engine-design.md. Plan: docs/superpowers/plans/2026-09-29-template-first-engine.md.
- [x] 1 Page fields and loaders
- [x] 2 Importer: pages, linked runs, per-page rescue (73 4:5 / 110 3:4 / 13 1:1)
- [x] 3 Best-pairing slot assignment, one 0.65 crop floor
- [x] 4 Placement payload: replay, edits, document text
- [x] 5 Planner moments, cover candidates, titles
- [x] 6 PageSearch
- [x] 7 Options from PageSearch on every path (CLI, rerender, Session incl. reroll, iOS)
- [x] 8 Worker constitution line removed, ETag content revision (not deployed)
- [x] 9 eval compare / rate
- [x] Final review fix wave; cover fix (white-card covers 11/17 → 1/17)
- [x] Installed on iPhone (2026-09-30)
- [ ] Owner: blind old-vs-new comparison and would-post ratings on the 8 IMG runs
- [ ] Device p95 composition latency (target ≤ 1.5 s)
- [ ] Deploy the Worker (constitution + ETag) — needs owner go-ahead
- [ ] Push main to GitHub — needs owner go-ahead
### Review
Implementers: Codex Luna High (Tasks 1-5), GPT-6.1 Sol (6-9 and most of the final fixes), Opus (finished the last fix wave and the cover fix after Codex ran out of quota). Reviews: Codex Luna, then Opus. 193 package tests, 13 Worker tests, 5 iOS UI tests pass.


## Taste loop and judge (2026-11-05)
Goal: taste is checked against the finished slides, not only page structure. Generate several
finished candidates per option, score each with a critic that looks at the result, pick the best,
and judge the output (Claude looks at the renders; the model judge is optional and gated).

Diagnosis (live run 20261101-191537-0f4392): options share 6-7 of the same photos; the same
planting moment appears on two adjacent slides in every option; ~40% of slides are a landscape card
at 55-66% coverage; the vocabulary collapses to one photo per page; covers are small corner titles.

- [x] 1. `TasteCritic` (Core/Taste): dead space, rendered face size, adjacent look-alikes
      (feature-print distance when available), scale rhythm, cover strength. Report per slide.
- [x] 2. Visual similarity in `CompositionContext` (precomputed feature-print distances for the
      pool; CLI/Session fill it, iOS stays optional).
- [x] 3. `PageSearch` returns the top-K distinct finished results; `composeSet` reranks by search
      score + critic score + photo overlap with options already kept.
- [x] 4. `ak14 taste <runDir>... --source <folder> --out <dir>`: recompose copies (never touch
      runs/), render, write one sheet per option, critic report (md + json).
- [x] 5. Judge loop: Claude judges before/after sheets on the 4 stored runs, records verdicts
      (would post yes/almost/no + defect tags) in the eval ratings format, tunes weights.
- [ ] 6. Model judge: point the existing ArtDirector judge at template-first top-K candidates
      (it currently skips them). Off by default; enable only if it agrees with the verdicts.
- [x] 7. E2E tests: look-alikes never adjacent when an alternative exists; critic flags a dead-space
      card; rerank stays deterministic. Full `swift test` + iOS device build.

### Review (2026-11-05)
- Built: `TasteCritic` (dead space, face size, look-alike neighbours, monotony, weak cover);
  feature-print distances stored per run in `cache/visual-distances.json` so reroll/recompose
  replay what the first composition saw; top-8 rerank in `composeSet` (score - critic - 3.0 x
  overlap); look-alikes count once toward a moment and pay a penalty inside the search; covers
  compete (planner rank costs 0.75/step, gated unplanned openers pay 1.5); `ak14 taste
  review|verdict|summary`.
- Results on copies of 4 stored runs (originals untouched): mean critic cost of designed options
  7.95 -> 3.07. Claude verdicts on 9 designed options: before 9 no; after 1 yes, 7 almost, 1 no.
  Critic agrees with verdicts on 87/87 decisive pairs -- biased, since the same agent wrote the
  critic and judged; owner verdicts are the real check.
- Remaining defects are mostly upstream of composition: mixed-event selection in legacy runs,
  a planner-chosen off-story cover (6d87c2 c2), weak covers when another option took the strongest
  portrait, an occasional lone landscape card, small default cover type.
- Verification: full `swift test --jobs 2` 206/206 passed; iOS device build succeeded.
  `sixtyPhotoPoolStaysInsideTheSimulatorGuard` (0.8 s wall clock) runs 0.36 s alone, 0.69 s in
  the suite, and failed at 1.2-1.4 s when the machine was heavily loaded (load avg 8-9).
- Not done: item 6 (model judge on top-K) needs paid calls and should be enabled only once it
  agrees with owner verdicts.
- Owner blind verdicts (18 sheets, 2026-11-05): before yes 3 / almost 3 / no 3, after yes 3 /
  almost 3 / no 3. Critic agreement 60/108 (56%). Older runs 547052 and 6a3c0b improved (4 options
  up a grade); live run 0f4392 regressed (c1 and c2 yes -> no); 6d87c2 one up, one down. Owner
  notes: multi-photo pages lack coherence, too many people per frame, white areas (6d87c2 only).
  The critic as tuned does not predict the owner's taste; recalibrate before shipping.

### Recalibration from owner verdicts (2026-11-05, composer-4)
- Planner covers win; other photos open only when no candidate fits a cover page.
- Look-alike threshold 0.42 -> 0.25 (near-duplicates only); two poses of one moment stay in sequence.
- Floating-card and weak-cover thresholds 0.72/0.85 -> 0.5; titled cover bonus 0.5 -> 1.5.
- A photo borrowed from the next moment pays 1.0 when it shares a slide with this moment's photos
  (not in input-order mode). Capture time and feature-print distance did not separate the owner's
  accepted pairs from rejected ones (both ~0.84); the planner's moments are the only event signal.
- Live run 0f4392: c2 returns to the owner's yes version (titled "Mist, tea, together", planting
  pair in sequence). c1 cannot open on the couple photo because the baseline now uses it, so c1 is
  eight single slides; left as is (baseline-cover rule predates this work).
- 208/208 tests pass. Owner to rate the 9 new sheets in taste10 (before verdicts carried over).

#### Owner verdicts on composer-4 (2026-11-07, taste10, 8 of 9 rated; 6a3c0b c1 unrated)
| run · option | before | composer-3 | composer-4 |
|---|---|---|---|
| 0f4392 c1 | yes | no | almost |
| 0f4392 c2 | yes | no | yes ("cringey cover text") |
| 0f4392 c3 | yes | yes | yes |
| 547052 c1 | almost | yes | almost |
| 547052 c2 | almost | almost | yes |
| 6a3c0b c2 | no | almost | almost ("bad photo selection for slide 3") |
| 6d87c2 c1 | no | almost | no |
| 6d87c2 c2 | almost | no | almost (dead-space) |
- Points (yes 2, almost 1, no 0) on the 8 rated: before 9, composer-3 7, composer-4 10.
- Newest run recovered from 1 yes to 2 yes; c1 is held back by the baseline-cover rule.
- Critic agreement with the owner: 83% overall (was 56%); 17/19 on the new after sheets, which
  the weights were not fitted to.
- Still wrong: slides that pair two events the planner put in one moment (6d87c2 c1 arcade +
  banquet; 6a3c0b c2 wedding stage + lunch hall), small cards on cream in 6d87c2, and the
  model's cover titles.

## No floating cards + A/B rating (2026-11-07, composer-5)
Proposal: docs/superpowers/specs/2026-11-07-aesthetic-posts-rethink.md (Q1 + Q2).
- [x] House pages for every option (family "house", like "layouts"): a landscape bridged edge to
      edge across two slides, a large framed card, the whole wide frame. (The stacked pair was
      built and removed: feature distance could not keep two events apart.)
- [x] Retire the 0.51-0.53 white landscape cards.
- [x] Tonal ground: any single-photo slide under 70% coverage on a white/cream page gets a ground
      drawn from its own photo (deep for tight options, light tint for airy); text flips to light on deep.
- [x] Critic and search: dead space on white/cream starts at 0.58; a toned card is judged at 0.5.
- [x] Renderers (CarouselRenderer, DocumentRenderer) draw `tone:<asset>:<deep|light>`.
- [x] `ak14 taste ab <dirA> <dirB> <out>`: blind side-by-side page; import stores preferences;
      summary reports win rates. Rate page gains per-slide love/cut marks.
- [x] E2E tests; full suite; review on copies (taste11) vs taste10; owner A/B.

- Not done: per-slide love marks on the rate page (the A/B page has per-slide cut marks).
- The taste10 vs taste11 A/B was never rated: the temp folder was cleaned and taste10 is gone.

## Postable without the owner (2026-11-12, composer-6)
Owner's brief: "set a goal that, without my help, you have to create what I intend to create."
Goal: every designed option on the stored runs keeps every rule the owner's ratings imply, checked
by a written contract (`ak14 taste contract`), and reads as one designed post: one ground, one
type voice, a real cover, no mixed-event slides.

- [x] One look per option (`Look`): a single ground for every slide that shows background (deep
      mat in the cover's hue for tight options, paper for airy), square-cornered cards, the title
      in one face (Instrument Serif, or tracked capitals for busy options), a shared grade, no
      date captions.
- [x] Cover words (`TitleVoice`): triads and worn words ("together", "memories", "vibes") are
      refused; the next choice is the planner's name for the cover's own moment; none is allowed.
- [x] House pages: full-width square (80% coverage) and a titled opener with a band for the title.
- [x] Scene kinship (`SceneKinship`): photos share a slide only when Vision's labels give them a
      common setting and the same occasion (dining, ceremony, ride, water), or they were taken
      within 20 minutes. Soft cost 5.0 in the search; `mixed-scene` finding in the critic.
- [x] The slide limit is a real limit: over-limit cost 12, charged during the search from a lower
      bound; the beam keeps the 8 most compact paths; shared pages always reach the shortlist;
      the rerank drops candidates over the limit when one fits.
- [x] `ak14 taste contract <dir>`: the owner's rules as checks on finished options.
- [x] `ak14 taste ab <dir> <dir> <out>` with one folder twice: stored original vs recomposition.
- [x] Selection: the ranker rewards a readable face (10% of frame height) where it used to reward
      three or more faces; `TasteProfile` fills the ranker's unused user-signal term.
- [x] App: exports and removed photos are logged by id and learned into
      `Application Support/AK14/taste-profile.json`; the next shortlist reads it. Options are named
      by their cover words. The replace sheet lists the same moment's photos first.

### Review (2026-11-12)
- Review on copies of the 4 stored runs (`.ak14-cache/taste/c6`): mean critic cost of designed
  options 2.39 -> 0.68. Owner contract: stored originals break 13 rules across 9 options; the
  recompositions break 0. Scene kinship flags the four originals the owner marked down for
  coherence and none of the three they rated yes.
- Tests: `swift test --jobs 2` 209/210. The one failure is
  `sixtyPhotoPoolStaysInsideTheSimulatorGuard` (0.8 s wall clock), which runs in 0.38 s alone and
  fails only under suite load, as recorded on 2026-11-05. iOS device-target build succeeded.
- Not verified: nothing was run on the phone. The app changes (taste learning on export, option
  names, replace order) compile for the device and the profile is covered by an E2E test, but no
  one has tapped through them.
- Not rated: no owner verdict exists for composer-6. The blind page is
  `.ak14-cache/taste/c6-ab/ab.html` (stored original vs recomposition, 9 pairs).
- Claude's own reading of the sheets, which is not evidence: the dark mat and the paper ground
  both read as designed; the tracked-capitals title is small next to the serif; 0f4392 c1 shows
  the planting scene on two consecutive slides; legacy run 6d87c2 c1 is still 12 slides for 10
  photos; 6d87c2 c2 still opens on the arcade ride the legacy plan chose.
- Open for the owner: rate the A/B page; say whether paper or the dark mat should be the default;
  go-ahead for paid planner runs (storyboard with events and title voice); commit.

## Owner decisions applied (2026-11-12, composer-7)

- [x] Import the owner's blind A/B file: recomposition 4, stored original 1 (of 5 rated)
- [x] Paper is the default ground; dark mat chosen automatically for dim photo sets
- [x] Planner prompt v11: one-setting moments, readable faces, plain 1-4 word titles
- [x] No scene label printed as a title when the planner offered none
- [x] Three paid planner runs (about $0.02); review set in `.ak14-cache/taste/c7`
- [x] Remove unused `Ground.dress` and `Ground.deep(for:)`

### Review

- Suite 209/210 (the load-only timing guard); iOS device build succeeded.
- Contract: c7 has 7 designed options and 0 broken rules; stored runs still 13 before, 0 after.
- No stored or new run has dim photos, so the dark mat is exercised only by the E2E fixture.
- Not verified: no owner rating of c7; nothing run on the phone.
- Open: the owner's note on photo choice is addressed only in the planner prompt, unmeasured.

## Developing photos (2026-11-12)

- [x] Import the owner's c7 ratings (3 yes, 3 almost, 1 no of 7)
- [x] Rate page asks once for an option the loop did not change
- [x] Level tilted open horizons (`Develop`, analyzer vision-4, render step, editor slider)
- [ ] Perspective correction
- [ ] Photo choice: the owner twice said the selection could be nicer

### Review

- Suite: 210 of 211 on the full run before the test fix; the fixed taste test passes alone. The other failure is the load-only timing guard.
- iOS device build succeeded. Nothing run on the phone; the Straighten slider is untested by hand.
- Levelling qualifies on 3 of 412 photos; no composed option has used it yet.
- vision-4 re-analyses every photo once (cache key changed).

## How the people come out (2026-11-12)

- [x] Triage v5 marks each photo none, good, ok or poor for how its people come out
- [x] The mark moves ranking, the planning pool, the planner (v12), covers and the contract
- [x] Burst choice weighs the worst readable face
- [x] Two paid runs; review set in `.ak14-cache/taste/c9`

### Review

- Suite 210 of 211 (the load-only timing guard); iOS device build succeeded.
- 6 and 7 of 88 photos marked poor; none used; four checked by eye and fair.
- c9 contract: 1 broken rule (a05714 c2 slide 5, photos from two settings on one slide).
- "The wedding day" run chose hill photos and no wedding photo. Not investigated.
- Not verified: no owner rating of c9; nothing run on the phone.

## Rules from the c9 ratings (2026-11-12)

- [x] Import c9 ratings (3 yes, 2 no)
- [x] First page shows someone who comes out well
- [x] No slide edge cuts through a person
- [x] Use the owner's brief when choosing the on-device shortlist (wedding run had no wedding photo)
- [x] Same-setting rule flags an option the owner rated yes (a05714 c2); recheck its threshold

### Review

- Suite 210 of 211 (the load-only timing guard); iOS device build succeeded.
- Contract on stored c9 layouts: both rejected options flagged, none of the three accepted for the new rules. Recomposition clears both.
- Not verified: no owner rating of c10; nothing run on the phone.

## The brief chooses the photos (2026-11-12)

- [x] With a brief and no event picked, the planner sees every event and keeps to one occasion
- [x] With a brief, every distinct moment is screened (up to 240, batches of 100)
- [x] Short sequence-intent lists are padded, not fatal
- [x] Same-setting check ignores carried-over slivers

### Review

- Suite 210 of 211 (the load-only timing guard); iOS device build succeeded.
- "The wedding day." now gives two wedding options; contract clean (c13).
- Contract on c9 ratings: flags both "no" options, none of the "yes".
- Cost with a brief about $0.012 per run (was about $0.006).
- Not verified: no owner rating of c13; the app's event/brief change not tapped through on the phone.

## Wedding ratings (c13, 2026-11-12)

- [x] Import (c1 no, c2 almost)
- [x] No food or detail across two slides
- [x] Idle or waiting people are not "good"; planner shows the occasion, food only when it looks good

### Review

- Suite 210 of 211 (the load-only timing guard); iOS device build succeeded.
- c14: lobby photo gone, no detail bridged, contract clean. Not rated.

## Edge-to-edge carousels and the roll's strongest story (2026-11-12)

The owner judged the hand-made tests (`.ak14-cache/taste/proto-1`) a real step up on every engine
output so far. Research rules: full-bleed 4:5, one grade, wide photos across slides with no face on
a seam, strongest frame first, quiet closer, varied shot scale, shared mood, 6-10 slides, no text.

- [x] 1. Edge family: full-bleed single page and 2-/3-slide bridges (4:5, 3:4); edge options use no
      shared card pages; every designed option may use it. Verify by recomposing c14 (no API cost).
- [x] 2. Triage v7: `mood` 0-5 (light, atmosphere, would hold as a full-frame print; independent of
      the brief) and `onBrief`. Ranker and planner notes use mood.
- [x] 3. Planner v14: research rules (cover, closer, scale rhythm, shared mood, 6-10, one per scene).
- [x] 4. Thin brief: fewer than 6 strong on-brief photos -> one option is the roll's strongest story,
      planned without the brief, and the run says so.
- [x] 5. Real runs: "The wedding day." and no brief on IMG; sheets beside proto-1; rate page.

### Review

- Suite 211 of 211 (timing guard passes alone); iOS device build succeeded.
- c18 wedding brief: brief judged thin (0 good-looking wedding frames, 50 elsewhere); c2 "Tea hills".
- c16 no brief: misty hills edge to edge. Neither rated yet.

## Goal: research contract on both briefs (2026-11-13)

- [x] Contract: edge to edge, no text, 5-10 slides, options share at most half their photos
- [x] Edge for all-landscape directions; no cover title on edge; no seam through people
- [x] Lookalikes, SHOWS SMALL planner notes, small-only moments dropped (planner v15)
- [x] Real runs (runs19, runs20) and recomposition

### Review

- No brief: 0 broken rules. Wedding: 1 (stage line-up runs small; only frame of its moment).
- Option-drop in the composer reverted (renumbered stored options).
- Suite 210 of 211 (timing guard passes alone); iOS device build succeeded.

## Longer stories from the whole roll (2026-11-13)
- [x] Planner told how many days the photos span; length scales: 1 day 6-10, 2 days 8-12, 3+ days 10-15 (up to 20).
- [x] Planner v16: at least 2 alternatives per moment when the pool has them.
- [x] Contract slide range 5-20 (Instagram's limit) instead of 5-10.
- [x] Re-ran the trip (no brief, and "Our whole trip.") into runs21; reviews r21o, r21t.

### Review
- Trip brief: 9-10 photos over 13-14 slides across hills, tea garden, lookout, arcade, beach (was 6 photos).
- No brief: 6-10 photos. Contract: one paper slide per option (tea-garden selfie), trip-brief options share 73% of photos.
- Suite 210 of 211 (timing guard, load only); iOS device build succeeded.

## Owner ratings on runs21 (2026-11-13)
- r21o c1 yes ("last slide mid / needed zoom"), c2 almost ("last slide is mid"); r21t c1 yes, c2 yes ("too many photos split").
- [x] Crop to the main group: people grouped by gaps; a clear minority standing apart may leave the frame whole, never in part. The subject that must survive an edge crop is that group, not the saliency region.
- [x] At most two photos split across slides before each extra costs 3.0.
- [x] e2e test: a wide sea group with a bystander fills an edge slide.

### Review
- Re-laid-out copies (runs22, reviews r22o/r22t): the beach group closer now fills its slide; trip c2 has 2 split photos instead of 4. No-brief contract clean.
- Still open: tea-garden selfie with faces at both edges floats on paper; the two trip options share 73% of photos.
- Suite 211 of 212 (timing guard, load only). Fable 5.2 review of the engine running in a delegate.

## Run of pictures, not split count (2026-11-13)
- Owner: the number of split photos does not matter; a monotonous run of pictures does. The rate page may ask which slide is off.
- [x] Rate page: "Slides that are off" toggles per sheet, saved as `offSlides` (older files still import).
- [x] Bridge cap removed. Each photo that reads like the previous one (same kind: people/detail/view, mean Lab within 10) costs 1.5 per photo already in the run; a split straight after a split costs 1.5.
- [x] Feels computed once per search (timing guard 0.76 s alone).

### Review
- runs23 / r23t: trip c2 alternates splits with single slides (3 splits, none adjacent). No-brief options unchanged and clean.
- Suite 211 of 212 (timing guard under load). Fable 5.2 review: docs/superpowers/specs/2026-11-13-taste-engine-review.md.

## Owner ratings with marked slides (2026-11-14)
- r23t c2 no (slides 1,5,6,12), c1 almost (1,3); r23o c2 almost (1,2), c1 yes (2).
- Causes: baseline cover blocked the planner's cover (c1 opened on a looks-2 selfie); "person cover" rule overrode the planner's landscape cover and fell back in story order (small crouching figure); paper-band tea selfie; split beach group; triage scored a flat grey view 5 and a peeking face as no people.
- [x] Baseline no longer constrains designed covers.
- [x] Fallback openers ranked by triage visual + emotional; gated pass needs visual >= 3.
- [x] Planner v17: cover is a person who comes out well and fills the frame.
- [x] Triage v8: flat grey views with nothing to hold the eye <= 3; partly shown faces are poor, never none.
- [x] Group-tagged photos never split; photos that can only run small are dropped while 5 remain.

### Review
- Fresh runs24 (r24t, r24o): no paper slides, no split groups; trip options open on the tea-garden couple and the girl with arms out. Contract: trip clean; no-brief options share 62% of photos.
- Seen but not fixed: arms-out poses repeat (two in the first five slides of several options).
- Suite 211 of 212. Timing guard is at its 0.8 s limit on this machine even at the previous commit: follow-up to speed up PageSearch.

## Weak closer (2026-11-14)
- r24t c1 yes; c2 almost, slide 8 "bad pic" (fence couple, triage looks 2, planner must-include and closer). No-brief download was empty.
- [x] Planner v18: closer visual 4-5, never 2 or below; leave out looks-2 frames when possible.
- [x] PageSearch: looks <= 2 is never required; a moment of only such frames leaves while 5 remain; a weak last photo costs 6.
### Review
- Recomposed copy (runs25/r25t): c2 now ends on the sea group (7 slides); contract clean. Suite 211 of 212 (timing guard), iOS build ok.

## Crops through people (2026-11-14)
- r25t c1 almost (slide 9: sea group cropped through people at both sides); r24o c2 no (slide 3, "bad crop": boy under a tree, face at the bottom edge, looks 2).
- Cause: Vision found 4 standing people and no faces in the sea group, missing those lying in the water.
- [x] A full-slide crop edge may not cut a person (same test as a seam).
- [x] Several people but no face found: no hard crop.
- [x] A group counts as filling only a single slide, never a split, so a group that cannot fill leaves.
### Review
- runs26 (r26t, r26o): sea group and the boy under the tree are out; trip contract clean; no-brief options share 67%. Suite 211 of 212 (timing guard), iOS build ok.

## Framing in triage (2026-11-14)
- r26t c1 yes (clean). r26o c1 almost, slide 10 "bad crop": seated man jammed in the lower-left corner, legs cut at the shins by the frame, dark empty roof above (triage looks 3, people good). c2 yes, slide 5 "weak selection": woman at the right edge, a big foreground rock, a dangling twig at the top (triage looks 4).
- Our crops only trimmed 6% off the top in both; the framing is in the photos themselves.
- Tried and reverted: dropping small (WhatsApp-size) copies. They are half the planner's picks, mostly friends' photos of the owner, and options full of them were rated yes.
- [ ] Tried and reverted: Triage v9: a person cut by the frame at a joint, a figure jammed into a corner with empty dark space, a stray branch or wire hanging in, or a foreground object bigger than the person is looks 2 at most (so the weak-frame rule leaves it out).
### Review
- Fresh run runs27 (b0c036) with v9: the porch man still scored 3 and the fog woman 4; the fog woman is still in c1. Triage sees low-detail thumbnails and does not apply framing rules, so the prompt change was reverted.
- Next (proposed, not started): Vision body-pose joints to detect a person cut at the knees or shins by the frame, as a deterministic feature.

## Framing check experiment (2026-11-14)
- Fable spec and experiment: docs/superpowers/specs/2026-11-14-framing-quality.md (section 7). $0.07. No arm passed as pre-registered; arm 4 (one photo at 768 px, closed questions plus device facts) with dead space counted anywhere catches both marked photos, flags 1 accepted (arcade ride). Post hoc, awaiting the owner's A/B rating.
- Owner: exact picks are left alone; for a bunch, keep flawed photos off the front and the end; never show a reason.
- [x] PageSearch: a looks-2 frame leaves a moment that has a better frame (fallbacks keep at least 5 photos).
- [ ] Framing check stage in the app: only if r29 is preferred and nothing is marked.
- [ ] Body pose and same-pose cost (distinctive poses only, 18 degrees).
### Review
- runs29 (copy of runs26 with arm-4 verdicts applied, recomposed): porch man and fog woman gone; trip c1 lost the arcade ride; trip contract clean; no-brief options share 78% (was 67%). Rate pages r29t, r29o.
- Suite 211 of 212: the timing guard measures 1.06 s alone, and 1.17 s without this change, so this change did not cause it. iOS device build ok.

## Autonomous taste loop, iteration 1-2 (2026-12-10)
- Neon (Gemini 4 Neon) research: /Users/soumya/Developer/AK14-taste/neon-carousel-research.md. Top ideas: cast photos by role, slide 2 is a second cover (Instagram resurfaces skipped carousels on it), closer chosen on purpose, vary distance, candid over posed.
- Review folders now live in /Users/soumya/Developer/AK14-taste (the in-repo .ak14-cache and runs/ were emptied between 2026-11-19 and 11-22).
- [x] Triage every moment (218) instead of the local top 70, CLI and iOS: the strongest cloud frames were never seen before. ~$0.012 a run instead of $0.007.
- [x] Baseline cover no longer reserved in composeSet (the 2026-11-14 fix only reached `distinct`): c1 lost the planner's cover and opened on a frame pulled out of a later moment, showing the couple twice.
- [x] Slide 2 is never the first half of a bridge (`bridgeOnSecondSlide` 4.0).
- [x] A group pose or selfie as the last photo costs like a weak closer.
- [x] Directions sharing more than half their photos get one planner repair (soft: never drops a direction).
- [x] A trip of 2+ days with no brief also gets the roll's strongest single story (6-9 photos) as c2.
### Review
- runs-i2a/b (recomposed runs-i1c): c1 opens on the woman in white against the clouds, slide 2 the lone figure over the cloud sea, ends on the waves at dusk; no repeated couple.
- runs-i2 (fresh): c2 is a 7-slide misty-hills edit. Still open: c1 ran 17 slides; arms-out poses repeat in every option (3 in c1); c2's cover is a small figure on a rock; c3 ends on a selfie.
- Suite 211 of 212 (timing guard, known). iOS device build ok.
- [ ] Same-pose cost (spec 2026-11-14 section 3.4): body pose in analysis, vision-5.

## Autonomous taste loop, iterations 3-4 (2026-12-10)
- Neon blind judge (judge-1, /Users/soumya/Developer/AK14-taste/judge-1/verdict.md): the session-start engine won 2 of 3 pairs. Failures named: a dark ride split across two slides, halves of a fog photo, the cluttered take of a portrait, the same arms-wide pose 3-5 times, four overlooks in a row, a 17-slide c1, murky line-up closers.
- [x] Editor's cut (`edit` stage, prompt edit v1): one call sees every finished option in slide order, a split photo as its two halves, and names photos to cut (misfire, offTone, repeat, badTake, weakEnding) or a better cover; cuts leave the direction's moments (at most a third, never below 5 photos) and the options are composed once more.
- [x] Same-pose cost (Codex): Vision body pose in analysis (vision-5), `PoseSignature`; only distinctive gestures (an upper arm 45 degrees or more from the body, or a wrist up) match; a repeat anywhere costs 1.5 then 3.0, plus 1.5 within three slides.
- [x] Splits: at most one per option and only of a photo with looks 4+ and a person in it, not night, flash or indoor (only for photos that could fill one slide within the crop floor).
- [x] Edge to edge, a moment needs only as many frames as it has kinds of picture (people, place, detail) while 5+ photos remain; a second frame of the same kind from one moment costs 4.0; the same scene (same kind, feature-print distance under 0.7) anywhere costs 3.0.
- [x] Multi-day length advice: 9-12 photos, never more than 14.
- [x] Triage thumbnails 384 px instead of 160 (same token cost at low detail); thumbnail folders keyed by size.
- Tried and reverted: triage rubric "fog is not a subject". The fog photo was a good frame; its two split halves were the misfires.
- Not a fix: planner reasoning medium/high (high needed a larger token cap); output varied as much as at low.
### Review
- Suite 211 of 212 (timing guard, known). iOS device build ok.
- Open: planner sample variance dominates; a thin strongest-story direction still repeats one scene when the planner requires the frames.

## Autonomous taste loop, iteration 5 (2026-12-10)
- Neon blind judge-2 (/Users/soumya/Developer/AK14-taste/judge-2/verdict.md), 3 fresh runs per engine, sides randomized: engine 44fa42f beat the session-start engine 04d187d in 3 of 3 trials; its E3 option was the only clean "yes".
- [x] Removed the strongest-story c2 for no-brief multi-day rolls: on this roll it was four frames of one couple in one tea field plus fog (judge-1 P2, eval new-2 c2).
- [x] Editor "offTone" cuts are taken only for dark or indoor frames: the model cut the coast from a hill trip and shrank every option to the hills.
- [x] Split costs are edge-to-edge only and apply to photos that fill one slide within `edgeCropFloor` (a 4:3 view does), so a people-less view shows whole on one slide.
### Review
- Recomposed eval v2-1: c1 hills to coast, 7 slides, no splits, closes on the waves at dusk.
- Suite 211 of 212 (timing guard, known). iOS device build ok.
- Blocked: the OpenAI account ran out of credits mid-eval (HTTP 429); fresh runs need credits.
- Open (judge-2): the same weak frames recur (fog shed, a man reclining against blank fog, a harsh sun selfie, the cluttered meditation take) because triage scores them 4-5; a stronger judge of the candidate pool is the likely next lever (owner decision on model and cost).
- Offline pool test: Neon marked 14 of 40 candidates as rejects; removing them barely changed c1/c2, and Neon's own best-8 closed on the fence line-up it had criticised. A stronger pool judge is not a clear win; the remaining gap is near judge noise on this roll. Next signal should be owner ratings of eval new-1..3 / v2-1.

## Style library (2026-12-30)
Spec: docs/superpowers/specs/2026-12-30-style-library.md. Reference: https://trycarouselai.com/ (its carousels are the bar).
- [x] Canvas document: photo papers, cut-outs, tilted objects drawn on both sides of a cut
- [x] Twelve looks on one safe board; own art; offline town names; facts counted from the roll
- [x] `ak14 styles`: every look on IMG/ (458 photos) in about 24 s with no model call
- [x] App: looks as covers, drafts sharpened on open, objects movable across cuts, sticker sheet with cut-outs
- [x] E2E: four tests over every look, ten sizes, two aspects, both orders
- [ ] On the iPhone: tap through the looks and time the draft stage (install dropped the connection on 2026-12-30)
- [ ] Owner rates the looks; cut or rebuild the weak ones
### Review
- Suite 211 of 212 (the known timing guard) before the four new tests, which pass. Device build succeeds.

## Grown-up looks as data (2026-12-30)
- [x] Themes and pages in `themes.json`; one engine; 12 themes (Monograph, Index, Linen, City Guide, Silver, Concrete, Noir, Oxblood, Forest, Nocturne, Checker, Feed)
- [x] Merged Camera Roll, Ticket Stub, Sunday Paper and Riso (Neon)
- [x] Mood on every look; mood filter in the app; rough drafts from existing thumbnails
- [x] Serve `themes.json` from the Worker so looks ship without a release (deployed 2026-12-30 with the owner's go-ahead; `npm run publish-themes`)
- [x] The Worker refused the `edit` and `strongest` steps, so app runs with the model never got the editor's cut (since 2026-12-10). Allowed and deployed with the owner's go-ahead; a test now compares the app's steps with the Worker's list.
- [x] PageSearch rebuilt every page's slots on each use, over half its time. 0.83 s to 0.37 s in debug; the timing guard passes again.
- [x] Superseded: eight looks are shown and the mood filter is gone

## Say it once, never the same twice (2026-12-30, owner feedback from the phone)
- [x] The home country is never printed; towns pair up ("Kochi & Munnar"); suburbs fold into their city
- [x] A place, title or weekday appears at most twice per carousel, in every look
- [x] Looks made together open on different photos with different words; colourways, covers and rhythm vary by edit
- [x] Remix button: lays a look out again; undo brings the last one back
- [x] The app lays photos out only on AK14's own pages. The 17V28 layouts and frames are still in the package but the app no longer uses them.
- [x] Owner: keep the 17V28 layouts and frames as a backup. The app does not use them.

## The judge, and the old engine out of the app (2026-12-30, owner feedback from the phone)
- [x] Saved images, screenshots and pages of text stay out; their dates are never printed
- [x] Landscapes keep their shape in every look
- [x] "Mid December" and every invented caption and chat removed; only facts are printed
- [x] Eight looks, chosen as a set by an on-device judge; mood filter removed
- [x] App and command line share `StoryEngine`; the old planner, composer and editing service are out of the app
- [x] From Astra's review: Remix could drop a hand-picked photo or do nothing; an older theme file could replace a newer one; Photobooth repeated faces; moving a slide to the end lost its background; adjusted cut-outs showed old pixels; a failed config request stopped everything; a photo flagged as sensitive could return
- [ ] On the iPhone: generate from a real roll and time it. Not checked: the new engine, text reading on every photo and Remix have only run on the Mac. Revisit at the next session with the phone free.
- [x] Owner: anything picked by hand is included. Photos tapped in "Find the best" are now in every look and survive Remix; "Pick my photos" and sharing already used everything.
- [ ] Next (Astra): remember recent designs across runs; keep imported 17V28 files out of the shipped app (about 52 MB) while keeping the backup
