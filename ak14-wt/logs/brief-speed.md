You are working in /Users/soumya/Developer/AK14 (Swift 6 SwiftPM + iOS app + Cloudflare Worker in backend/worker). Other agents are editing Sources/Core/Layout/* and Sources/iOSApp/Editor/* at the same time. You may ONLY edit:
- Sources/Director/**
- Sources/iOSApp/StoryPipeline.swift
- backend/worker/src/index.js
- Tests/CLITests/ (new or existing director tests only)
- docs/reviews/2026-09-27-director-latency.md (new)
Do not touch other files. Do not commit. Do not run git stash/reset/checkout. Never print or read .env secrets. Do NOT make paid model calls (no `ak14 run` against the real API, and no curl to the Worker).

Problem: on the owner's iPhone, the AI "director" step takes 34–69 s per generation (measured from the run manifests' stage timings). Users flip between options and abandon runs. The goal is to make it roughly 2× faster with no loss of quality.

Steps:
1. Measure offline. The recorded request/response exchanges are in runs/*/llm/*.json (triage, planner, occasion split). Work out, for each call, the input size (number and size of images, prompt text length) and the output size, plus which calls run one after another versus in parallel. Read Sources/Director/ArtDirector.swift, OccasionSplitter.swift, ResponsesClient.swift, Prompts.swift, StoryPipeline.swift and the Worker proxy to understand the chain.
2. Write docs/reviews/2026-09-27-director-latency.md: where the time goes, and a ranked list of changes with the expected savings. Candidates:
   - smaller or fewer thumbnails for triage (the thumbnail tier, JPEG quality)
   - trimming the prompt and schema
   - running independent calls concurrently (for example, the occasion split alongside triage when possible)
   - capping the output (max output tokens, more compact JSON)
   - streaming
   - reasoning effort settings in the request
   - caching repeated system prompts
3. Implement the safe, clearly beneficial ones: those that don't change what the model sees in a way that could hurt quality, or that you can argue are neutral. Keep request and response schemas compatible. Record anything risky in the doc as a proposal instead of implementing it.
4. Verify: `swift build`, then `swift test` (all must pass; there are currently 105). If you touched iOS files:
   `cd iOS && xcodebuild -project AK14iOS.xcodeproj -scheme AK14iOS -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/ak14-dd-speed build 2>&1 | grep -E 'error:|BUILD (SUCCEEDED|FAILED)'`
   If you touched the Worker, run `node --check backend/worker/src/index.js`.

Implement now. Do not ask for confirmation; you are running non-interactively. End with a short report: the changes made, the expected savings, and the test results.
