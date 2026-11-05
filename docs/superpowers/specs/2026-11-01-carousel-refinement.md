# Carousel refinement: selection, composition, and finishing

## Outcome

AK14 should turn a personal photo set into a carousel a style-conscious person wants to post with only small edits. The visual direction is candid and editorial: expressive moments, confident photo scale, intentional typography, and coherent pacing. Imperfection may carry the story. No fixed gendered palette, compulsory decoration, or aesthetic quotas.

## Scope

1. Improve the existing reduction and planner path so expressive alternatives survive and slide targets do not become photo-count constraints.
2. Improve authored-page search with demonstrable composition regressions, maintaining important photos, face safety, and coherent options.
3. Refine the photo-focused options and direct-editing experience where an observed issue warrants it. Persisted documents remain the preview/export source of truth.
4. Add meaningful end-to-end tests and examine rendered results from real stored runs. Existing tests are the baseline, not proof of post-worthiness.

## Quality gates

- An expressive burst alternate can beat a technically stronger generic frame without weakening safety.
- The planning request gives visual evidence for important candidates and distinguishes photo selection from slide count.
- Exact-set preserves every input exactly once; keep-order preserves reading order.
- Layout improvements have counterexample fixtures that fail on the previous implementation.
- Resolved crops retain at least 65% of the photo, protect faces, and match persisted placements.
- Search remains bounded and deterministic; small and mixed-orientation sets produce usable output.
- Generate, direct edit, switch/return, undo/redo, save/reload, and export retain the same document revision and edits.
- Package tests and a physical-device iOS build pass. The owner prohibits simulators entirely: never open, boot, or use one. UI verification must use a physical device; if unavailable, report that gap and continue non-simulator checks.

## Evaluation

Freeze the existing output before recomposition. Compare the same real event, stored direction, seed, and input photos. Record fallback rate, crop retention, photo counts, page repetition, and composition time as diagnostics. Inspect rendered covers and complete sequences; do not claim owner preference from diagnostics or an AI review.

Use synthetic fixtures for reproducible behavioral regressions and real photos for visual assessment. Deterministic transport fixtures prove the app's model contract; fresh live-model quality remains a separate check. Avoid paid calls, deployment, or distribution as part of the initial local improvement pass.

## Coordination

Luna owns bounded selection and layout implementation tasks. Opus 5.5 provides independent product and code review. The parent integrates changes, writes cross-pipeline tests, and verifies the native experience. Preserve pre-existing UI-test and README edits; do not clean the untracked worktree directory as part of this work.
