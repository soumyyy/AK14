# Framing quality: catching photos that are badly framed in the original

Status: proposal (2026-11-14), experiment run the same day. Follows
`2026-11-13-taste-engine-review.md`. No source changed. **Read section 7 first: the experiment
did not pass as written, and it changes the rule in 3.3 and the pose test in 3.4.**

Probe scripts and their output are in the session scratchpad
(`/private/tmp/claude-501/-Users-soumya-Developer-AK14/0bb19bf3-cd07-463b-8ab2-1e584e4e2609/scratchpad`:
`probe/main.swift`, `metrics.py`, `labels.json`, `metrics.json`). They are throwaway; section 5
says what to keep. Sections 1 to 6 were written before any model call. Section 7 holds the
experiment results. No owner rating exists yet for anything proposed here.

## Summary

- Screening cannot see framing. It is sent 160-pixel thumbnails (`ThumbnailTier.triage`,
  `Sources/Core/Thumbnails.swift:6`), 60 to a call, with eight other questions. The dangling
  twig in the fog photo is two pixels wide at that size. (Written before the experiment. Arm 2
  in section 7 shows size is not the whole cause: at 768 pixels the same wording still scored
  the porch man 4.)
- The planner sees 384-pixel copies. It made both r26o photos must-include, with the screening
  note "visual 3/5, people good" printed beside each. Nobody asked it about framing.
- Measured on the roll, geometry alone does not separate marked slides from accepted ones. "Leg
  cut between knee and ankle" is true of 3 marked photos and 3 accepted ones. Vision finds
  neither the rock nor the twig.
- Recommendation: a **framing check** on the planning pool only (about 40 photos). One
  768-pixel photo per request. The vision model answers fixed questions about what it sees; it
  gives no score. A small rule in Core turns the answers into clean, minor or flawed. Flawed
  caps looks at 2, so the weak-frame rule that already exists leaves the photo out.
- Body pose is added to on-device analysis for one job only: repeated poses.
- Cost: measured at 1.1 cents for 49 photos, on top of about 0.7 cents per run today.
- Experiment result (section 7): no arm passed as written. With the device facts the check
  caught the fog woman 3 of 3 times and missed the porch man by one answer. A rule changed
  after the fact catches both; it is unrated. The check is recommended only after the owner
  rates runs28 against r26o. Two other changes are recommended now (7.6).

## 1. What "badly framed" means

A frame has four edges and a fixed area. Framing is good when the edges and the area serve the
subject, and bad when they work against it. That gives six faults. Each has a fact that can be
observed and a reading that needs judgement.

| Fault | Observable fact | Why it reads badly | Who can measure the fact |
|---|---|---|---|
| Cut at a joint | A frame edge crosses the main person at the neck, wrist, elbow, knee, shin or ankle. A cut at the chest, waist or mid-thigh is clean. | The limb looks amputated; the eye stops at the edge. | Vision body pose: the last joint found on a limb, and whether the person mask touches that edge. A vision model. |
| Crammed with dead space | The subject sits against an edge or in a corner, and at least half the frame is space that carries nothing (dark, blank wall, ceiling, floor). | The picture looks like a mistake of aim. Fog, sky and water are not dead: they are the picture. | Person mask for position. Dark share for one kind of dead space. Dead versus calm needs a vision model. |
| Intrusion | Something enters from an edge and belongs to nothing in the picture: a branch, a wire, a stranger's arm. | It pulls the eye to the edge. | A vision model only. A canopy of trees and a stray twig look the same to a threshold. |
| Foreground dominates | An object in front is larger than the main person and is not what the photo is about. | The viewer cannot tell what the subject is. | A vision model only. Vision's foreground mask returned the person and nothing else. |
| Partial face | A prominent face is cut by the edge, hidden, or peeking. | The person would not choose this frame. | Face box against the edge (5 of 458 photos). Hidden and peeking faces need a vision model. Screening v8 already marks these poor. |
| Pose repetition | Two photos close together in the post show the same pose (arms out, the same lean). | The post reads as one idea repeated. This is a fault of the sequence, not of a photo. | Vision body pose, compared between photos. |

One fault is not enough. The owner accepted a woman cut at the ankle on a cliff, a seated woman
cut at the shin, and a man cut at the knee beside a view. Each has one fault and a reason for
it. The two r26o photos each have three or four at once:

- Porch man (`IMG_2115.HEIC`): cut at the shin, pushed to the lower left, upper half dark and
  empty, tilted 7 degrees.
- Fog woman (`661e52c8…JPG`): one leg cut at the shin, pushed to the right edge, a rock larger
  than she is, a twig hanging in at the top.

So the working definition is: **a photo is badly framed when two or more faults occur together,
or when a prominent face is partial.** It is a hypothesis from 9 marked and 21 accepted photos
and is tested in section 5 before it is built.

## 2. Approaches compared

### 2.1 What the probe measured

Vision body pose, person segmentation, foreground mask, attention saliency and faces were run on
all 458 photos in `IMG/` (33 seconds on the Mac at 1024 pixels; the same at 384 pixels). The
labelled set comes from the 11 rated options that record `offSlides` (r23 to r26): 9 photos on
marked slides, 21 photos that only ever appeared on unmarked slides.

On the two r26o photos:

| | Porch man | Fog woman |
|---|---|---|
| Body pose | 17 joints. Both knees found (y 0.88, 0.96), no ankle or foot. | 18 joints. Right foot found on the rock, left knee at y 0.91, no left foot. |
| Person mask | 21% of the frame, centre (0.38, 0.80), touches the bottom edge along 31% of it. | 6% of the frame, centre (0.79, 0.77), box ends at x 0.92, touches the bottom. |
| Space outside the person | 59% near black. | 1% near black. |
| Foreground mask | The man only. | The woman only. The rock is not found. |
| Top-edge intruder (dark shape joined to the top edge) | Not found. | Found, but the same test fires on 8 of 21 accepted photos (tree canopies). |
| Vision aesthetic score | 0.33 | 0.56 |

Against the labelled set and the whole roll:

| Rule | Marked (9) | Accepted (21) | Roll (458) |
|---|---|---|---|
| Leg cut between knee and ankle, person touches the bottom edge | 3 (porch man, fog woman, fence couple) | 3 | 64 |
| Person in the lower part, 40% or more of the rest near black | 1 (porch man) | 0 | 16 |
| Person centre 0.25 or more off the middle | 1 (fog woman) | 0 | 20 |
| Face box at the frame edge | 0 | 0 | 5 |
| Person and face entirely in the bottom third | 1 (boy under the tree) | 1 | 15 |
| Any of the above | 4 | 4 | 101 |
| Arms out (wrist far to the side of the shoulder) | 0 | 3 | 19 |

Readings:

- The joint-cut fact is detected correctly and is useless alone: 3 marked, 3 accepted.
- The two rules with no accepted hit had their thresholds chosen after looking at these 30
  photos. They prove the fact is measurable, not that the rule is right.
- Vision's aesthetic score overlaps completely (marked 0.23 to 0.56, accepted 0.36 to 0.72).
- Arms out works. Two flagged photos were viewed and both show it; the 2026-11-14 note "arms-out
  poses repeat" is about exactly these accepted photos. 16 of 19 flags are the same at 384
  pixels.
- A side finding: on the sea group that was cropped through people (r25t c1 slide 9), stored
  human rectangles found 4 of 8 people and body pose found 6, spanning x 0.21 to 0.82.

Not every marked slide is a framing fault. Of the 9, the sea group was our crop, and three
(`IMG_2083`, `IMG_2131`, `IMG_2054`) were not viewed for this document.

### 2.2 The candidates

Prices use the rates implied by the r26o manifest: about $0.10 per million input tokens and
$0.50 per million output tokens (planner call: 16,466 in, 2,774 out, $0.0030).

| Approach | What it catches | How it fails | Cost per roll |
|---|---|---|---|
| A. Another screening prompt rule (v9) | Nothing, as tested. | 160-pixel images, 60 per call, one more clause in a long rubric. Light and atmosphere set the score. | none extra |
| B. Pose joints as a rule | Joint cuts, exactly. | 3 accepted photos for 3 marked. 64 photos flagged on the roll. Says nothing about corners, rocks or twigs. Seated and crouching bodies give odd joint order. | none; on device |
| C. Saliency and dead-space metrics | Dark dead space; off-centre subject. | Cannot tell fog from a blank wall. Attention saliency landed on the face only in both photos, so it measures nothing the face box does not. Thresholds fitted to 30 photos. | none; on device |
| D. Pretrained aesthetic or composition models on device (Vision aesthetics, a converted composition network, zero-shot image-text matching) | General appeal. | Vision's score overlaps. Image-text models are weak at spatial relations ("left of", "larger than"). A converted third-party network raises the first-party asset rule and has no evidence on this roll. | none; one more model in the app |
| E. Per-photo vision-model critique at high detail, shortlist only | All five single-photo faults in principle, including the two no detector reaches. | Unproven here. A free score would drift the way screening does. Could flag accepted photos. Needs network and consent, like screening. | 1 to 2 cents |
| F. Pairwise judge ("which of these two is better framed") | The better frame inside a burst. | Gives an order, not a verdict. The porch man was the best of 3 similar frames and the only photo of his moment; he would win his pair. Calls grow with pairs. | 2 to 5 cents |
| G. Judge the finished slide strip (`ArtDirector.judge`) | Faults as posted, after our crop. | Too late: the planner has already built the story on the photo. Many slides per image again. | under 1 cent |
| H. Fix by cropping tighter | A subject crammed in a large original. | Cannot fix a joint cut, a rock or a twig. Half the picks are 960 by 1280 copies with no pixels to spare. | none |

### 2.3 What the comparison says

Only a model that has seen many photographs can read intent, and it can only do so when it is
shown the photo large enough and asked one thing. That is E. But E as a score repeats the
screening failure in a new place. The fix is to split the work: **the model observes, a rule
decides.** The model answers closed questions about facts ("where does the frame cut the main
person"). The rule from section 1 counts the faults. The rule is plain code, it can be checked
against every accepted photo, and nothing is fitted to the owner's ratings.

Geometry (B, C) is not thrown away. It keeps two jobs it does well: pose repetition, which is a
comparison between photos and needs no judgement, and stating measured facts to the model so
that it checks them instead of discovering them.

## 3. Recommended design: the framing check

### 3.1 Where it plugs in

```
analysis (on device)  ->  screening (160 px, batch)  ->  ranker picks the planning pool
   + body pose                                              |
                                                     FRAMING CHECK  (new; pool only, 768 px, one per request)
                                                            |
                                              planner (sees the framing note)  ->  PageSearch
                                                                                    + same-pose cost
```

| Stage | Change | File |
|---|---|---|
| Analysis | Add body pose (`DetectHumanBodyPoseRequest`) and person segmentation. Store per photo: joints, person box, share of the frame, which edges the person touches, the last joint found on each limb, the dark share outside the person, and a pose signature. Analyzer version becomes `vision-5` (every photo is analysed once more). | `Sources/Analysis/VisionAnalyzer.swift`, `PhotoFeatures` |
| Thumbnails | New tier `framing`, 768 pixels on the long edge, quality 0.82. Made only for the planning pool. | `Sources/Core/Thumbnails.swift` |
| Director | New stage `framing` between screening and planning. One request per pool photo, eight at a time. Not run when the owner picked the exact photos (every photo is kept and its position is left alone), nor when the owner has not agreed to model help. | `Sources/Director/ArtDirector.swift`, new prompt `framing.system.md`, schema in `Schemas.swift` |
| Rule | `FramingRules.verdict(_:)` in Core turns the answers into clean, minor or flawed. It becomes a row in the rule table proposed on 2026-11-13 (`photo-framing`, scope photo). | new `Sources/Core/Taste/FramingRules.swift` |
| Screening record | Flawed sets `visualValue = min(visualValue, 2)`. A partial prominent face sets `people = poor`. Nothing is shown to the owner: the report and the rate page say nothing about it. | `TriageScore` |
| Planner | The photo's note line gains `framing flawed` or `framing minor` with the fault names. This goes to the model only. The planner is told not to open or close on a flawed photo. | `ArtDirector.swift:383` |
| PageSearch | No new code for single photos. The existing weak-frame rule (`PageSearch.swift:176-184`) already makes a looks-2 photo never required and drops its moment while five photos remain; the weak-closer cost (`:676`) and the opener gate (`:598`) already read the same value. | none |
| PageSearch | New soft cost `samePose` for pose repetition (section 3.4). | `PageSearch.swift`, `PageScore.swift` |

The check runs before the planner on purpose. Run after it, a dropped photo leaves a hole the
planner cannot refill. Run before it, the planner picks another frame of the same moment.

### 3.2 The questions

One photo, one request. The request carries the photo and one line of measured facts from the
device, worded as things to verify, for example: `measured: one person, 21% of the frame, centre
lower left; legs leave the bottom edge below the knee; 59% of the rest is near black`. The model
returns one object. Every field is a closed list except the description.

| Field | Values |
|---|---|
| `subject` | person, group, thing, view |
| `cut` | none; clean (chest, waist, mid-thigh); joint (neck, wrist, elbow, knee, shin, ankle); head (part of the head or face is outside the frame) |
| `placement` | centred, third, edge, corner |
| `emptyShare` | little, some, half or more |
| `emptyKind` | calm (sky, fog, water, a view that belongs), dead (dark, blank wall, ceiling, floor, ground) |
| `intrusion` | none, minor, distracting; plus what it is in at most three words |
| `foreground` | none, supports the subject, competes (larger than the main person and not what the photo is about) |
| `faces` | none, whole, partial (cut, hidden or peeking) |
| `level` | level, tilted by accident, tilted on purpose |
| `view` | only when `subject` is view: holds the eye (a ridge line, light, a figure), or flat |
| `describe` | two sentences written before the answers; kept in the stored call record only, never shown |

The prompt says to describe before concluding and contains no score and no word such as
"good" or "bad". It names no kind of post.

### 3.3 The rule

Faults, from the answers:

| Fault | Condition |
|---|---|
| joint cut | `cut == joint` |
| crammed | `placement` is edge or corner, and `emptyShare` is half or more, and `emptyKind == dead` |
| off to the side | `placement` is edge or corner (counted only when "crammed" is not) |
| intrusion | `intrusion == distracting` |
| foreground | `foreground == competes` |
| tilt | `level == tilted by accident` |
| partial face | `faces == partial` or `cut == head` |
| flat view | `subject == view` and `view == flat` |

Verdict:

- **flawed**: a partial face; or a flat view; or two or more other faults.
- **minor**: exactly one other fault. The planner is told; nothing is dropped.
- **clean**: none.

When the device measurement and the model disagree on a joint cut (pose says the ankle is in the
frame, the model says cut at the shin), the fault is not counted. The measurement is the more
exact of the two on that one question.

Without network or consent there is no check. The measured facts are printed in the planner's
fallback notes and nothing is dropped, because geometry alone flagged as many accepted photos as
marked ones.

### 3.4 Pose repetition

On device, no model call. From the stored joints of the main person:

- **Signature**: the direction of each upper arm and forearm relative to the line from neck to
  hip, left and right (four angles), plus whether each wrist is above the shoulder. Photos with
  fewer than both shoulders and one elbow found have no signature.
- **Same pose**: mean angle difference under 25 degrees and the same wrists-up pattern. "Arms
  out" in the probe is the special case of both upper arms within 30 degrees of horizontal.
- **Cost**: in PageSearch, a photo whose pose matches a photo within the previous three slides
  costs 1.5, the amount the run-of-pictures rule already charges for a photo that reads like the
  one before. A second match in the same option costs 3.0.

The 25 degrees and the three-slide window are starting values with no rating behind them. The
check in section 5.3 sets them from the roll before any owner round.

### 3.5 How it would have handled the known cases

"Expected" means what the rule returns if the model reports what is plainly visible at 768
pixels. None of it has been run.

| Case | Expected answers | Verdict | Effect |
|---|---|---|---|
| Porch man, r26o c1 slide 10 | cut joint (shin); corner; half or more, dead; tilted | flawed (3 faults) | looks 3 becomes 2; no longer must-include; the "Night outside" moment leaves |
| Fog woman, r26o c2 slide 5 | cut joint (shin); edge; foreground competes; intrusion (twig) | flawed (3 to 4) | looks 4 becomes 2; planner takes the other misty-hillside frame it already listed |
| Boy under the tree, r24o c2 slide 3 | subject at the bottom edge, cut at the neck or chest; intrusion or foreground (trunk, leaves) | flawed | already looks 2 |
| Sea group cut by our crop, r25t c1 slide 9 | not a fault of the original | clean | not this check. Body pose finding 6 of 8 people (rectangles found 4) feeds the crop guard from 2026-11-14. |
| Peeking or partly shown face; selfie pushed into a corner | faces partial | flawed | people poor, as screening v8 intends but cannot see at 160 pixels |
| Flat grey-sky view | subject view; flat | flawed | looks capped at 2 (v8 caps at 3, which still passes the weak-frame rule) |
| Weak closing photo (fence couple, "bad pic") | cut joint (shin); one fault unless more is reported | minor at least | weak-closer cost already applies once looks is 2; if the check returns minor, this case is not fixed by it |
| Repeated arms-out poses | not a single-photo fault | clean | `samePose` cost separates them or drops one |
| Accepted: woman on the cliff, seated woman, man beside the view | one joint cut each | minor | kept |

### 3.6 Cost and time

- Pool size: 40 photos in r26o; allow 60.
- Input: about 350 tokens per 384-pixel image today (measured). Allow 1,400 at 768 pixels, plus
  a prompt of about 500 tokens per request. 60 requests: about 115,000 tokens, $0.012.
- Output: about 150 tokens per photo with low reasoning. 60 photos: 9,000 tokens, $0.005.
- Total: **about 1.7 cents for 60 photos, 1.1 cents for 40**. A run costs about 0.7 cents today.
  Results are stored by content hash and analyzer version, so a second run on the same roll
  pays only for photos new to the pool.
- Time: one more round of requests, eight at a time, each a few seconds. Expect 10 to 20
  seconds added before planning.
- On device: pose and segmentation on 458 photos took 33 seconds on the Mac with five other
  requests. Phone time is not measured.

### 3.7 What this does not do

- It does not train or fit anything on the owner's ratings. Ratings are used once, to check the
  rule.
- It does not judge our own crops. `CropPlanner` and `SlotAssignment` keep that job.
- It does not rescue a photo by cropping tighter. The porch man might survive a crop to his
  lower two thirds; that is a later change to `CropPlanner` and would need the check run again
  on the cropped frame.
- It does not replace screening. Screening still chooses the pool from 240 thumbnails cheaply.

## 4. Why not the alternatives

- **Pose rules alone** would have dropped three photos the owner accepted to catch three they
  marked, and the next roll would bring a new geometry rule. This is the pattern the
  2026-11-12 lesson warns about.
- **A sharper screening prompt or larger screening images** raises the cost of every screened
  photo (up to 240) to fix a question that matters for 40, and keeps a single score doing three
  jobs.
- **A pairwise judge** answers "which", not "whether". The porch man had no rival.
- **Judging the finished strip** is the right place to catch our own mistakes and the wrong
  place to choose photos.

## 5. Experiment before any build

Cost: under 10 cents. Needs the owner's go-ahead because it sends about 40 photos to the model.
No app code changes; one throwaway script that posts to the same endpoint `ak14` uses.

### 5.1 Set

The 30 labelled photos (9 marked, 21 accepted) plus the rest of the r26o planning pool, about
45 photos. The owner's marks stay hidden from whoever reads the output until the table is
printed.

### 5.2 Arms

| Arm | Image | Per request | Question | Purpose |
|---|---|---|---|---|
| 1 | 160 px | 45 | v9 wording, score | Reproduce the failure |
| 2 | 768 px | 45 | v9 wording, score | Is size alone enough? |
| 3 | 768 px | 1 | section 3.2 questions, no measured facts | The design without device facts |
| 4 | 768 px | 1 | section 3.2 questions with measured facts | The design |
| 5 | 768 px | 6 | as arm 4 | Can it be batched to cut cost? |

Arms 3 and 4 run three times each to measure how stable the answers are.

### 5.3 Pass

Build only if arm 3 or 4 meets all of these:

1. Flawed for the porch man, the fog woman and the boy under the tree, in all three repeats.
2. Flawed for at most 2 of the 21 accepted photos.
3. Flawed for at most a quarter of the pool, so the planner still has material.
4. The same verdict on at least 90% of photos across the three repeats.
5. Recorded cost within 2 cents for the pool.

Then, with no model call: apply the verdicts to a copy of runs26, recompose (`ak14 taste
review`), and confirm slide 10 of c1 and slide 5 of c2 are gone, the contract is clean and both
options still have at least five photos. Send that copy to the owner as a blind A/B against
r26o.

For pose repetition: print every pair of photos in the roll that the signature calls the same
pose, as a contact sheet. Read it. Adjust the 25 degrees until the sheet holds arms-out pairs
and no unrelated pairs, then recompose runs24 and count arms-out photos in the first five
slides (two today in several options).

### 5.4 If it fails

- Arm 2 passes: the cheaper fix is a 768-pixel second screening pass on the pool with the v9
  wording. Use that and drop the question list.
- Arms 3 and 4 flag accepted photos: read which fault did it and raise the bar (three faults, or
  drop "off to the side"). Re-score from the stored answers; no new calls.
- Nothing passes: keep body pose for pose repetition and for the crop guard, print measured
  facts in the planner notes, and stop. Do not ship geometry as a filter.

## 6. Build order, if the experiment passes

| # | Build | Verify |
|---|---|---|
| 1 | Body pose and person mask in analysis (`vision-5`); stored framing facts | `ak14` run on IMG: facts for the two r26o photos match section 2.1; iOS device-target build |
| 2 | `framing` stage, prompt, schema, `FramingRules`; looks cap and planner note | Fresh paid run on IMG, no brief: both r26o photos absent, cost recorded; CLI end-to-end suite |
| 3 | `samePose` cost | Recompose runs24: at most one arms-out photo in any five neighbouring slides; timing guard still passes |
| 4 | Owner round on fresh runs. Nothing about framing is shown in the app, the report or the rate page. | Ratings copied to `docs/taste/` |

## Owner decisions (2026-11-14)

1. The experiment was approved and run (section 7).
2. When the owner picks the exact photos, every one is kept and its position is left alone.
   The framing check does not run. When the owner gives a bunch of photos, a flawed photo is
   kept away from the front and the end, and is left out when at least five others remain.
3. No reason is ever shown. The report and the rate page say nothing about framing.

## 7. Experiment results (2026-11-14)

Scripts, prompts, images and every raw response are in `.ak14-cache/taste/framing-exp/`
(`exp.py`, `score.py`, `framing.system.md`, `triage-v9.system.md`, `raw/`). The endpoint, model
(`gpt-6-luna`), reasoning effort and request shape are those of
`Sources/Director/ResponsesClient.swift`. Set: 49 photos (9 marked, 20 accepted, 20 more from
the r26o planning pool; one accepted photo is not in that run's index). The v9 prompt was
rebuilt from the wording in `tasks/todo.md`; the original was never committed.

**Cost: $0.070** for 304 requests, from token counts at the app's price table. One pass of the
design over 49 photos cost $0.0109 uncached.

### 7.1 Against the pass criteria

F is flawed, m is minor, c is clean; one letter per repeat.

| Arm | Porch man | Fog woman | Boy under tree | Accepted flawed (max 2 of 20) | Pool flawed (max 10 of 40) | Same verdict in all repeats (min 90%) | Cost per pass |
|---|---|---|---|---|---|---|---|
| 1. 160 px, 49 per request, v9 score | looks 3 | looks 3 | looks 3 | 0 | 0 at looks 2 or below | one run | $0.0011 |
| 2. 768 px, 49 per request, v9 score | looks 4 | looks 3 | looks 3 | 0 | 0; one photo not returned | one run | $0.0033 |
| 3. Questions, no device facts | c m m | F m F | m c m | 0 / 1 / 1 | 3 / 2 / 4 | 61% (flawed or not: 92%) | $0.0108 |
| 4. Questions with device facts | m m m | F F F | c c c | 1 / 1 / 2 | 6 / 6 / 5 | 67% (flawed or not: 86%) | $0.0109 |
| 5. As 4, six per request | m | F | c | 1 | 6 | one run | $0.0081 |

**No arm passes.** Arm 4 is the best: it meets the limits on accepted photos, pool share and
cost, catches the fog woman every time, and fails on the porch man, the boy and stability.

### 7.2 What the answers show

- **Size alone does nothing.** At 768 pixels with the v9 wording the porch man went up to
  looks 4. The score follows light and mood whatever the rule says. Arm 2 is not a fallback.
- **The device facts help.** With them the model reported the porch man's shin cut 3 of 3
  times (2 of 3 without) and "half or more, dead" 3 of 3 times (0 of 3 without).
- **The porch man missed by one answer.** The model placed him at a third, not at an edge or
  corner, so "crammed" never fired and he had one fault. The rule in 3.3 tied dead space to
  position; the photo shows they are separate.
- **The model did not report the two faults only it could see.** The twig was never
  "distracting" (once "minor" in six passes). The rock "competes" in 2 of 6. The fog woman was
  caught by the shin cut and the edge position. Across 147 answers in arm 4: distracting
  intrusion 3, competing foreground 7.
- **The boy under the tree is read as a clean waist-up portrait, centred.** No question asks
  whether the head sits at the very bottom of the frame. The device measure "person and face
  in the bottom third" does catch him (section 2.1). He was already looks 2.
- **"Flat view" was never reported** in 294 answers. That rule is untested.
- **The one accepted photo flagged every time** is the arcade ride (`IMG_2335`): riders' faces
  are behind the restraints, so "partial face" fires. In the trip run it is a split photo the
  owner did not mark.
- **Unstable answers are the borderline ones.** A photo with one fault picks up or loses a
  second between passes. A stored verdict per photo (by content hash) hides this from the
  owner but does not remove it.

### 7.3 A rule changed after seeing the results

This is post hoc. It was chosen on the same 49 photos and proves nothing until it is rated.

Change: **dead space (half or more, dead) is a fault wherever the subject sits.** Re-scored
from the stored answers at no cost (`score.py`, "v2"):

| Arm | Porch man | Fog woman | Boy | Accepted flawed | Marked flawed (of 9) | Pool flawed (of 40) | Flawed or not, same in all repeats |
|---|---|---|---|---|---|---|---|
| 3 | c m m | F m F | m c m | 0 / 1 / 1 | 1 / 0 / 2 | 4 / 2 / 5 | 90% |
| 4 | F F F | F F F | c c c | 1 / 1 / 2 | 4 / 4 / 2 | 8 / 8 / 7 | 86% |
| 5 | F | F | c | 1 | 3 | 7 | one run |

With arm 4 and a majority of three passes, 8 of 49 photos are flawed: 4 marked (porch man, fog
woman, the peeking figure in the tea bushes `IMG_2083`, the corner selfie `IMG_1921`), 1
accepted (the ride), 3 unrated pool photos. Verdicts: `verdicts-arm4-v2.json`.

### 7.4 Applied to a copy of runs26

`.ak14-cache/taste/runs28` is a copy; runs26 is untouched. A control recomposition of the copy
with no change reproduced r26o exactly.

1. Verdicts written into the copy's stored screening scores only (`apply.py`), then
   `ak14 rerender … --recompose`. **The porch man left c1** (13 slides to 12). **The fog woman
   stayed in c1 and c2.** The weak-frame rule only stops a looks-2 photo being required and
   drops a moment made only of such photos. Her moment has a second frame, so the search was
   free to keep her.
2. **This needs a code change in `PageSearch.swift:176-184`:** a looks-2 photo leaves a moment
   that has another frame above looks 2 (or pays a cost when chosen). It is a gap in today's
   rule whatever is decided about framing.
3. With that change emulated by editing the stored directions in the copy (`emulate_drop.py`):
   both photos are gone. c1 has 11 slides and c2 has 8; the seated woman on the rock took the
   fog woman's place in c2. In the trip run, c1 lost the arcade ride (the accepted photo the
   check flags) and has 8 slides; c2 is unchanged.

Not checked: the contract. `.build/debug/ak14` has no `taste` command.

### 7.5 Pose repetition

Sheet: `.ak14-cache/taste/framing-exp/pose-sheet.png` (24 pairs; the first three are from the
49-photo set, the rest are sampled across the roll by distance). Script: `pose_pairs.py`.

- **The signature in 3.4 fails as written.** At 25 degrees it calls 4,510 pairs in the roll the
  same pose, because people standing with their arms down all match.
- **Fix: only a distinctive pose can repeat**: an upper arm more than 50 degrees off the body
  line. 93 of 458 photos qualify.
- Read on the sheet: every sampled pair up to a distance of 17 degrees is a real repeat (arms
  out, lying on the rock, a hand on the head). From 19 to 23 degrees two of four pairs are
  unrelated. **Threshold: 18 degrees** (116 pairs in the roll, many of them bursts).
- In the 49-photo set it finds exactly the three arms-out portraits and pairs all three. Two
  of them are slides 1 and 3 of r26o c1. It misses the two-person arms-out photo (`f2539392`).

### 7.6 Recommendation

Build in this order. Steps 1 and 2 stand on their own evidence. Step 3 does not, and waits for
a rating.

1. **`PageSearch`: a looks-2 photo leaves a moment that has a better frame.** Found in 7.4.
   Verify by recomposing a copy of runs26 with the fog woman's score set to 2.
2. **Body pose and the person mask in analysis; `samePose` cost** with the distinctive-pose
   gate and 18 degrees. Verify as in section 6, step 3.
3. **The framing check, arm 4 with the changed rule, one pass, verdict stored per photo.** Not
   before the owner rates runs28 blind against r26o. Go if runs28 is preferred and none of its
   slides is marked. About 1.1 cents per 49 photos.

Dropped from the design: the intrusion and foreground questions as faults (the model does not
report them reliably), the flat-view rule (never fired), the 768-pixel scored pass (arm 2), and
six photos per request (it saves a quarter of a cent and its verdicts were not repeated).

Still open: the boy-under-the-tree case needs either a question about the head at the bottom
of the frame or the device measure as a fault; neither was tested with the model. The changed
rule has been checked only on the photos it was chosen on.
