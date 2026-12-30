
## 2026-09-26
- Never chain `swift test | grep ... && git commit && git push`: the grep succeeds even when tests fail, so a failing tree got pushed. Check the "Test run with … passed" line first, then commit in a separate step.
- Tests over composed carousels must not assume a style axis survives: runs have random ids (seeds), and the composer's diversity remedy may legitimately nudge an axis. Assert invariants (counts, bounds), not seed-dependent values. Run the suite three times after touching the composer.
- Don't impose hard aesthetic rules (such as a time limit for grouping). The owner wants grouping driven by how photos look together, with every rule a soft cost.
- Codex delegation: always run `codex exec ... < /dev/null`. Without it, Codex waits on stdin forever ("Reading additional input from stdin..."). Pass images with `-i` only when the prompt comes on stdin, because `-i <FILE>...` swallows the positional prompt.
- A wait loop that greps `ps` for a pattern also contained in its own command line waits on itself forever. Use `pgrep -f` on the actual binary (codex-darwin), or wait on a PID or a completion file.
- Luna's sandbox can't read fixture photos or run the simulator, so its "checks passed" never covers e2e or UI. Always run the full suite and the UI test before merging.

## cursor-agent -p stops to ask for confirmation (2026-09-27)
In print mode, Cursor models (gpt-5.6-luna-high) propose a design, ask "please confirm", and exit without editing. Every brief must end with: "Implement now. Do not ask for confirmation; you are running non-interactively."

## Server config versions must stay loadable by shipped apps (2026-09-27)
Deploying the Worker shipped `configVersion: 2` (an additive field). Installed apps accept only version 1, so every generation failed. Rules:
- Before deploying the Worker, run `swift test --filter workerStyleConfigVersionIsSupported`.
- Additive fields keep the version number. Bump it only alongside a client release that supports the new version.
- After a deploy, load `/v1/config` with the app's own `StyleConfigClient.fetch`.

## A critic judged by its own author proves nothing (2026-11-05)
Claude wrote the taste critic and then judged the renders itself: 87/87 agreement. On the owner's
blind ratings the critic agreed on 60/108 pairs (56%, chance), and the live run 0f4392 went from
3 yes to 1 yes. Claude's taste (fill the frame, no repeated shots) is not the owner's (story
coherence, a titled cover, one moment per multi-photo page). Rules:
- Measure taste changes against blind owner verdicts (`ak14 taste page` + `import`), never self-ratings.
- Weight the newest real run above legacy runs with mixed-event selections.
- Same-moment shots on consecutive slides read as a sequence to the owner, not as a repeat.

## Owner ratings do not live in a temp folder (2026-11-12)
The session scratchpad under /private/tmp is cleaned by macOS after about three days. The
composer-3 and composer-4 review folders (sheets, layouts, verdicts.json) were deleted, so those
17 owner verdicts can no longer be tied to layouts. Rules:
- Review folders the owner will rate go under `.ak14-cache/taste/` (in the repo, git-ignored).
- Every imported rating file is copied to `docs/taste/` the day it arrives.

## A soft cost cannot be decided at the end of a beam search (2026-11-12)
The slide limit was charged only on finished paths. Paths that shared a slide paid at once, fell
out of the 48-wide beam, and every finished path was over the limit; raising the weight changed
nothing. Rules:
- Charge a limit as soon as a lower bound proves it broken, and keep a few of the most compact
  paths in the beam whatever they score.
- When a weight change has no effect, print the beam (finished paths by slide count) before
  changing another weight. Three guesses cost more than one histogram.

## A new page role must not reuse an existing role name (2026-11-12)
Restricting `pageRole == "cover"` to the first slide silently changed every imported cover page
and failed 20 tests. New behaviour gets a new role (`opener`).

## 2026-11-12: a rating page must not show the same sheet twice

- The c7 rate page listed before and after for options the loop had not changed. The owner rated five identical sheets twice and the marks differed on three.
- Rule: before sending a page to the owner, check that every card is a different image. Treat one yes/almost/no mark as plus or minus a step; decide on blind A/B pairs.

## 2026-11-12: look at a detector's output before trusting it

- Vision's horizon request reported confidence 1.0 on a foggy hillside and the "levelled" result tilted the trees.
- Rule: for any automatic photo edit, render before/after pairs on real photos and read them before wiring the edit into the pipeline. Gate on evidence the detector does not supply itself.

## 2026-11-12: rules from complaints make an option inoffensive, not impressive

- After 54 ratings the owner said none of the outputs had been impressive. Each "no" had become a rule that removed the thing complained about; nothing pushed toward what a good post looks like.
- Rule: before adding another rule, render a hand-made ceiling from the same roll (`.ak14-cache/taste/proto-1`). If the hand-made version beats the engine, the gap is in what the engine aims for (photo choice, layout), not in a missing ban.
- Rule: check the brief against the roll. "The wedding day" had about 8 snapshots in a 458-photo roll whose strong material was the misty hills; no layout fixes a thin pool.

## 2026-11-13: a family filter can hide a new family

- The edge family existed, but every all-landscape direction fell back to card pages because `candidateFamilies` keeps only families with a slot shaped like the photos. Nothing warned.
- Rule: when adding a family or page kind, print which families each option searched (not only which it used) on a real run before judging the output.
- Rule: never drop or renumber options in the composer; stored edits and recomposition key on option ids. Report a repeat instead.

## Check a hypothesis against the yes ratings too (2026-11-14)
- A slide marked off for "weak selection" was a small forwarded copy, but so were half the photos in options the owner rated yes. Before turning a property into a rule, count how often it appears in approved options; only rule on what separates the off slides from the approved ones.

## A fix to one call site is not a fix (2026-12-10)
- The 2026-11-14 fix "the baseline cover constrains nothing" changed `distinct()` but `composeSet` still seeded `usedCovers` with the baseline cover, so the same owner complaint (c1 loses the planner's cover) came back.
- Rule: when a fix removes a constraint, grep every place the constraint is applied (here `baseline` + `cover`) before calling it done.

## Look at the funnel before the ranking (2026-12-10)
- Two thirds of the roll's moments were cut by a local score before any model saw them; prompt and composer rules could never choose what never arrived.
- Rule: when selection is the complaint, print how many moments reach each stage and look at what was cut.

## Look at the slide, not the photo (2026-12-10)
- "Fog misfires" in judge-1 were the two halves of one well-scored misty photo split across slides. Rubric changes to triage could not touch it, and the editor missed it while it saw the whole photo.
- Rule: when a slide looks bad, find which photo and which crop or split produced it before changing how photos are scored.

## Cache keys must change when a thumbnail size does (2026-12-10)
- Raising the triage tier to 384 px kept serving cached 160 px files, so the first test of it measured nothing.
- Rule: after changing any thumbnail size, check one cached file's pixel size before reading results.

## Compare with the bar, not with the last version (2026-12-30)
- Six weeks of ratings compared the engine with itself. Each round got safer and plainer, and none was near the product the owner had in mind.
- Rule: at the start of any taste work, put the current output next to the named reference in one image. If they are different kinds of thing, change the kind before tuning weights.

## Try the smallest and the strictest input (2026-12-30)
- Every look rendered well on 26 photos; nine photos in a fixed order crashed one. Test 1, 2, 3 and odd counts, and keep-order, before calling a layout done.

## Judge a look on photos that are not yours to choose (2026-12-30)
- On the owner's phone every look said "India", over and over. My test roll had one dominant town, so I never saw the fallback to the country, and I read "the place name is true" as "the place name is worth saying".
- Rules: never print the user's own country. Say any place, title or weekday at most twice in a carousel (`Board.fresh`). Test with photos from several towns, one town, and none.

## Same input, new edit (2026-12-30)
- "Repeatable" was tested and "different next time" was not, so each run changed only tilts, and every look opened on the same photo.
- Rule: a new run or a remix must change the opener, words, colours or rhythm. `eachNewEditIsItsOwn` checks it.

## A server copy can be older than the app (2026-12-30)
- The first remote theme file would have replaced newer bundled themes. Anything downloadable needs an edition, and the newer one wins.

## A test that always fails is a finding, not weather (2026-12-30)
- The timing guard was written off as "known, load only" from 2026-11-05 to 2026-12-30. Ten minutes with `sample` showed real waste: over half the search rebuilt a list it already had.
- Rule: profile a timing failure once before calling it known. The note must say what was measured.

## When a step may fail quietly, test that it can succeed (2026-12-30)
- The director carries on without a refused step, so nobody saw the Worker refusing `edit`. When client and server each keep a list, add a test that compares the two.

## A fallback must not undo a rule (2026-12-30)
- "Fewer than eight good photos, so use everything" let screenshots, forwarded images and flagged photos back in. A preference could give way, but a rule gave way with it.
- Rule: keep "should not be there" apart from "not very good", and only relax the second. Tests must cover the case where little is left.

## A preference is not a promise (2026-12-30)
- Crops were scored, so a landscape still became a portrait whenever nothing else was waiting. What the owner would call wrong belongs in the one function every look goes through (`Board.photo`), not in each look's choices.

## Do not fill silence (2026-12-30)
- Invented captions, and a time where a worn-out weekday had been, read as random text. If no fact fits, print nothing.

## Run a flaky test on the last commit before blaming the change (2026-12-30)
- One session test was seeded by the run's ID, which holds the time. It failed 4 of 6 times before this work too.

