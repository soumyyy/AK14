You are working in /Users/soumya/Developer/AK14 (Swift 6 SwiftPM). You may ONLY edit:
- Sources/Core/Compose/ComposerEngine.swift
- Tests/CLITests/ComposerE2ETests.swift (add a test; keep the existing ones passing unchanged)
Do not touch other files. Do not commit. Do not run git stash/reset/checkout.

## Problem (owner review of real carousels)
On the 4:5 portrait canvas, a landscape photo (4:3 or 16:9) cannot go full-bleed without cropping more than 30%. `choosePrimitive` therefore gives it `.hero`, which the clean policy renders as "hero.clean": the whole photo small and centred on a white card, with large dead white above and below. Real carousels are full of these and look unfinished. The imported 17V28 vocabulary (`context.vocabulary`, `DesignedSet`) has single-slide 4:5 pages that stack 2 landscapes (`17v28-layout-1x1v`: 2 slots, both landscape) and 3 landscapes (`17v28-layout-1x3`). `TemplateVocabulary.place` fills such a page when a plan slide has that many photos and they fit (crop ≥ 65%, faces fit). So the fix is in grouping: landscapes from the same moment should share a slide, and the stacked page then hosts them.

## Spec (only when `cleanOutput` is true and `context.vocabulary` is not empty; otherwise behaviour is unchanged)
1. Define "floating": a photo whose full-bleed crop loss on this canvas is > 0.3. It is the same test `choosePrimitive` uses (`1 - min(a / canvas, canvas / a)`, where `a` is the image aspect and `canvas` is width/height of `context.aspect`). Add a helper `floats(_ id:, context:) -> Bool`.
2. Stack capacity: compute once per `group` call the set of photo counts `n` for which the vocabulary has a single-slide set matching `context.aspect`, with exactly `n` slots, every slot `aspect > 1.15` (landscape), and no seam-crossing slot. For 4:5 this is typically {2, 3}.
3. In `group(...)`'s segment `cost`:
   - `m == 1` and the photo floats: add `+0.6` (cover: `+0.3`). A lone landscape on a white card is the look to avoid; it is still allowed when nothing better exists.
   - `m >= 2`, every photo in the segment is a landscape (aspect > 1.15), and `m` is in the stack capacity: subtract `0.5` from the segment cost, AFTER all existing terms. The story-link gate (`pairHasStoryLink`, cost 2.5) and the disharmony terms stay, so unrelated photos are never pushed together.
4. The grouping axis: when `style.grouping == "single"`, the maximum group size is currently 1. Under this policy, allow landscape-only segments up to the largest stack capacity even for "single": a stacked landscape page reads as one band, not a collage. Mixed or portrait groups stay forbidden for "single". Implement this so that `maxSize` allows the size and `cost` returns `.infinity` for any non-landscape-only segment with m ≥ 2 under "single".
5. In `evaluate`, the grouping-axis term counts multi-photo slides. Do not count landscape-only stacks as "multi" when grouping is "single", so the axis does not punish them.
6. Keep everything deterministic. Do not change `choosePrimitive`, `splitUnhostedGroups`, the templates, or the resolver. `splitUnhostedGroups` already splits a stack back into singles if no template hosts it.

## Test (ComposerE2ETests, e2e style like the existing tests; use `FixtureFactory` and the real pipeline or `ComposerEngine.compose`)
Build a scene of at least 6 photos where 2–3 are landscape (e.g. 4032x3024) from the same moment (same scene, a few minutes apart, so they are story-linked), with the rest portrait. Compose a direction with grouping "single" and one with "mixed". Assert:
(a) in each, at least one slide resolves to a template whose ID contains "1x1v" or "1x3" (resolve through `LayoutResolver` with the context vocabulary, or read the run's layouts);
(b) the number of single-landscape "hero.clean" slides is lower than with an empty vocabulary.
Also run the full `swift test` (all must pass; there are currently 110).

Implement now. Do not ask for confirmation; you are running non-interactively. End with a short report: the changes, and the test results.
