# Multimodal NLE

A macOS-native, agent-operable multimodal video editor. This repository is in
early implementation: the L1 timeline model supports multi-track sequences with
razor/slide/slip/markers, exact rational speed, transform keyframes, audio
gain/fades/automation, nested sequences, and JSON v1/v2→v3 migration; the app imports local video,
plays a preview of the layered timeline, and supports undo/redo; L2 uses a
custom Metal compositor for transforms, opacity, blend modes, transitions,
per-frame animation, color grading, `.cube` LUTs, chroma key, and polygon masks,
shapes audio with `AVAudioMix`, analyzes frames with a headless scope API,
exports H.264/HEVC/ProRes, and saves `.mnle` project documents. A headless auto-edit loop analyzes music, plans seeded beat-montage candidates, scores them with a deterministic structural evaluator, refines the winner, and exports a probed MP4 plus a `.mnle` proposal and JSON report. A local semantic sidecar transcribes talking-head audio with whisper-small, detects shots, embeds frames with Chinese-CLIP, and drives a transcript/B-roll rough cut. A P3 planner layer adds a local theme planner plus a user-keyed cloud planner (OpenAI/Anthropic/DeepSeek/Gemini/custom) whose key lives in Keychain and whose vision input is a storyboard the sidecar extracts locally. P4 adds structured content templates (camera review, vlog) with first-class photos, Ken Burns/pan/push motion, animated titles/name cards, intro/outro, and a dedicated AI conversation page. The app now uses
a Resolve-style four-page shell (剪辑 / 音频 / 调色 / 交付) with a CapCut-style action
strip: icon + Chinese-label buttons, direct preview manipulation
(move/scale/rotate), trim handles, drag-and-drop media, context menus, a help
panel, and a first-run walkthrough. The timeline draws real thumbnails and audio
peaks; the grading page has live scopes; the deliver page handles presets,
progress, cancel, and export history. A Swift tool-loop agent edits an existing
sequence from a natural-language instruction through the 26 typed tools, streams
the model's text, self-reviews deterministically, ranks up to three candidates,
and optionally sends sampled draft frames for vision critique; every apply is
one undo step. The AI tool engine remains headless and transport-agnostic.

## Quick start

```bash
source tools/env.sh

# L1 package + tests
swift test --package-path packages/TimelineCore

# Headless AI tool engine
swift test --package-path packages/EditTools

# P1 auto-edit loop (music + media -> scored candidates -> MP4)
swift test --package-path packages/AutoEdit

# P2 semantic and P3 agent sidecar tests (no network)
(cd services/semantic && uv run pytest)
(cd services/agent && uv run pytest)

# L2 composition/playback/export tests
swift test --package-path packages/RenderPipeline

# Headless export smoke test (writes an MP4 and a .mnle document)
swift run --package-path packages/RenderPipeline nle-export \
  --input tools/.cache/sample.mp4 \
  --output tools/.cache/m4-demo.mp4 \
  --preset youtube --fps 30

# Replay a saved project through the same render path
swift run --package-path packages/RenderPipeline nle-export \
  --project tools/.cache/m5-demo.mnle \
  --output tools/.cache/m5-demo.mp4 \
  --preset youtube --fps 30

# M6: keyed green screen over a graded, LUT-mapped background plus a masked layer
swift run --package-path packages/RenderPipeline nle-export \
  --project tools/.cache/m6-demo.mnle \
  --output tools/.cache/m6-demo.mp4 \
  --preset youtube --fps 30

# Apply an agent tool plan to a plain project JSON and write the result
swift run --package-path packages/EditTools nle-tools \
  --project tools/.cache/m6-tools-project.json \
  --plan tools/.cache/m6-tools-plan.json \
  --output tools/.cache/m6-tools-project-updated.json

# AppUI model tests
swift test --package-path packages/AppUI

# Generate the Xcode project, then build/test the app
xcodegen generate
xcodebuild -project MultimodalNLE.xcodeproj -scheme MultimodalNLE \
  -destination 'platform=macOS' \
  -derivedDataPath tools/.cache/DerivedData build
xcodebuild -project MultimodalNLE.xcodeproj -scheme MultimodalNLE \
  -destination 'platform=macOS' \
  -derivedDataPath tools/.cache/DerivedData test

# Lint
swiftlint --strict
(cd services/semantic && uv run ruff check . && uv run mypy --strict . && uv run pytest)
(cd services/agent && uv run ruff check . && uv run mypy --strict . && uv run pytest)
```

## What works

- `packages/TimelineCore`: Swift 6 package with exact `RationalTime`, half-open
  `TimeRange`, UUID IDs, the v3 Project/Sequence/Track/Clip model with markers,
  track flags, embedded-audio mode, transforms, blend modes, transitions,
  validated JSON and v1/v2→v3 migration, nested-sequence references with cycle/depth checks, trim/insert/overwrite/ripple, razor
  split, slide, slip, marker, and track edits, constant rational speed, transform
  keyframes/easing, audio gain/fades/automation, color grades, `.cube` LUT
  references, Cb/Cr chroma keys, still-image/text sources, nested-sequence references, and normalized polygon masks; 262 tests and
  94.9% line coverage.
- `packages/EditTools`: transport-agnostic AI tool engine. 26 typed tool
  invocations (placement, trim, markers, tracks, plus `set_clip_*` for
  transform/blend/transition/speed/animation/audio/color/LUT/chroma-key/masks),
  `expected_timeline_version`, atomic plans with rollback, structured error
  codes, generated-ID results, and JSON in/out, plus a deterministic versioned
  structural evaluator (`EditScore` v2: beat alignment, style-conditioned pacing
  fit, jump cuts, text layout, hook time, aspect ratio); 56 tests. The contract
  is `docs/spec/agent-tools.yaml` (v4); the 26-tool catalog is mirrored in Swift
  for the agent prompt and drift-tested against the YAML. The agent system prompt
  lives in `services/agent/prompts/system.md`.
- `packages/AutoEdit`: auto-edit orchestration. P1: `CreativeBrief` (style,
  pacing, music, target duration, platform, must-include media, seed),
  `EditPlan` plus a deterministic compiler, seeded beat-montage candidates, a
  bounded score-refine loop (slide/merge/split cuts), Accelerate/vDSP beat
  analysis, export probe, and the `nle-autocut` CLI. P2: Unix-socket
  `SemanticClient`/`SemanticSidecar`, transcript-driven cuts with filler/pause
  removal, Chinese-CLIP B-roll retrieval, `nle-narrative`, and narrative scores
  (coverage, relevance). P3: `ThemeMontagePlanner`, `AgentClient`/`AgentSidecar`,
  `LLMPlanCompiler`, and the `nle-agent` CLI. P4/P5: `TemplatePlanner`/
  `TemplateCompiler` for review, vlog, tutorial, interview, and promo templates,
  first-class photos with fill/Ken Burns, multiline typewriter text, narration
  subtitles, music ducking, tutorial step markers, intro/outro, and the
  `nle-template` CLI. The instruction agent adds `EditAgent` tool loop on
  existing sequences, cue resolver, media perception, deterministic
  self-review, candidate ranking, streaming conversation, and opt-in vision
  review; 66 tests. The AI conversation page selects a template, saves reusable
  presets, applies as a new sequence or appends to the current timeline,
  re-cuts the selected B-roll segment, or edits the current sequence from an
  instruction. P1 is model-free; P2 uses local models only; P3/P4/agent cloud
  mode needs the user's key.
- `packages/RenderPipeline`: layered `CompositionPlan` (one segment list per
  visible video track, per-track audio, embedded video audio), exact `CMTime`
  conversion, a custom Metal `AVVideoCompositing` with transforms, opacity,
  blend modes, cross-dissolve/wipe/slide transitions, per-frame keyframe
  evaluation, speed scaling, audio gain/fades/volume automation, a single
  grade/LUT/key/mask shader path, a CPU mask rasterizer, a headless luma
  waveform and Cb/Cr vectorscope analyzer, a `FrameSampler` for stills/scopes,
  a `PlaybackController` that shares the export renderer, H.264/HEVC/ProRes
  export with platform presets and progress/cancel, `.mnle` project documents
  with security-scoped bookmarks, still/text layers with a generated base track,
  a `ShotMatcher`/`FrameColorStats` pair for bounded shot matching, and a
  headless `nle-export` command that can wrap a file or replay a saved project;
  99 tests, including nested-sequence expansion and export.
- `packages/AppUI`: Resolve-style four-page editor. Bottom page switcher
  (剪辑 / 音频 / 调色 / 交付), project browser with recent `.mnle` files, media pool with
  thumbnails and double-click append, viewer with timecode transport, five-tab
  inspector, sequence list and nested breadcrumb, and a timeline v2 drawn in AppKit: track headers with mute/lock/hide,
  real video thumbnails and audio peaks, zoom/scroll, snapping, trim handles,
  drag/drop insertion, context menus, and the existing edit tools. The preview
  lets you drag/scale/rotate the selected clip directly. The color page has a
  temperature/tint wheel, effect chain, and real waveform/vectorscope scopes;
  the deliver page has platform presets, progress/cancel, and in-memory export
  history. The audio page has its own track list, original-audio toggle, mixer
  panel, and full-width timeline; the playhead follows playback and scrolls the
  timeline. Manual keyframes can be added at the playhead and dragged on a curve
  canvas, and a Vision-based stabilization pass writes position keyframes. Icons
  carry Chinese labels, and a help panel plus first-run guide explain every real
  feature; 93 tests. A 5-second autosave writes a recovery document and the
  project browser can restore it; exports queue and persist, missing media can
  be relinked, and lift/gamma/gain plus “匹配上一镜” live on the color page; the clip inspector adds a draggable speed curve, freeze frames with duration choices, reverse with audio, and editable bezier mask handles.
  Photos and transparent PNGs import as 3-second still clips
  that can be extended indefinitely; text is an editable model object; a built-in
  Twemoji sticker panel and PNG import share the same still-image path.
- `apps/MultimodalNLE`: SwiftUI app using AppUI.
- `services/semantic`: Python 3.12 sidecar. PyAV decoding, faster-whisper
  `small` (CTranslate2 int8, VAD, word timestamps), histogram shot detection,
  Chinese-CLIP ViT-B/16 embeddings, a fingerprint cache, brute-force cosine
  search, and a Unix-domain-socket JSON-lines server; 13 pytest tests plus
  ruff/mypy strict. Weights live in `tools/.cache/semantic`.
- `services/agent`: Python 3.12 sidecar for cloud planning and the tool loop.
  Provider presets (OpenAI, Anthropic, DeepSeek, Gemini, custom
  OpenAI-compatible), PyAV storyboard extraction, JSON plan validation with one
  corrective retry, conversational `turn` with tool schemas and token usage,
  OpenAI-compatible SSE streaming, schema-validated vision `critique` on frame
  paths, and a Unix-domain-socket JSON-lines server; 33 pytest tests plus
  ruff/mypy strict. API keys are per-request and never persisted.
- `project.yml` -> XcodeGen project; app builds and tests on macOS.

## AI tool surface

`packages/EditTools` is the authoritative mutation API for agents. Placement,
trim, marker, and track tools sit next to `set_clip_*` tools for every M4–M6
render field. One call looks like this:

```json
{
  "tool": "set_clip_color",
  "arguments": {
    "clip_id": "9cd5dd37-33c5-4810-b606-9ce07d0c620b",
    "color": { "exposure": 0.5, "saturation": 1.2 }
  },
  "expected_timeline_version": 0
}
```

`transition`, `animation`, `lut`, and `chroma_key` accept `null` to clear;
`masks` accepts `[]`. Multi-step edits belong in one atomic plan. The full
contract is `docs/spec/agent-tools.yaml` (v4); the system prompt is
`services/agent/prompts/system.md`.

## Not implemented yet

- Auto-edit limits: multi-template composition and visual template editing,
  style transfer from a reference clip, re-cutting is a deterministic same-kind
  shot swap (not semantic sentence re-planning), constant tempo only
  (80...180 BPM), and one talking asset per narration template. Planner
  candidates can be appended to the current timeline; the instruction agent
  rewrites the current sequence in place using the existing 26 tools.
- Tutorial steps use text markers with a fixed cadence fallback (not semantic
  step detection); interviews show one name card (no diarization/speaker
  switching).
- Subtitles have no word-level karaoke timing, style presets, or SRT export.
- LanceDB (the v0 index is JSON/npz + brute-force cosine), CLIP/SAM.
- Group transforms, ramps, and transitions on the nested clip itself; nested
  placement is not in the agent tool schema yet. Creating/nesting sequences
  from the agent needs an explicit tool-schema change.
- Title templates/effects libraries, true color wheels/secondary qualifiers,
  and animated mask paths.
- Real-time audio meters.
- Transition audio crossfades and rotated transition sources.
- MCP/HTTP transport for the tool engine and per-launch auth; the current
  transport is the Unix-socket sidecar with per-command validation.
- Golden-file comparison for export; the CI workflow has not run on a remote
  runner yet, and distribution signing/notarization is not configured.

The next step is P8: animated mask paths, multi-template composition, style
transfer, and multi-speaker interviews. In-place agent edits are done; creating
or nesting sequences is explicitly out of v1 until the tool schema is approved.

## Toolchain

All downloaded tools, Python installs, package caches, build output, and the
Python 3.11 backup live inside this repository:

- `tools/.toolchain/` — XcodeGen, SwiftLint, uv, Python 3.12.16.
- `tools/.cache/` — uv, pip, SwiftPM, DerivedData, lint/typecheck caches.
- `tools/.backup/` — Python 3.11 framework/app backup before the system upgrade.

`source tools/env.sh` puts the repo-local tools first on `PATH`. The only
intentional exception to the "everything in the repo" rule is the system
Python 3.12.10 installed by ADR 0003.

## Layout

```text
apps/MultimodalNLE/          SwiftUI app entrypoint
packages/TimelineCore/       L1, pure Swift, no UI/AV dependencies
packages/EditTools/          AI tool engine, depends only on L1
packages/RenderPipeline/     L2 layered Metal compositor, export
packages/AppUI/              SwiftUI views
services/semantic/           L3 Python sidecar (ML later)
services/agent/              L4 Python sidecar: LLM gateway + validation
docs/spec/                   layer specs; timeline-core is the first one
docs/adr/                    architecture decisions
tests/                       app tests and future golden/integration tests
tools/                       repo-local toolchain, wrappers, coverage
```

See `AGENTS.md` for the non-negotiable rules and `docs/spec/` for the v0 specs.
