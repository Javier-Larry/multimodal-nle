# Multimodal NLE

**A DeepSeek-native, agent-operable video editor for macOS.** Tell the agent
what to cut: it can search the web, plan the edit, and change a real timeline
through typed tools. Review candidates and their scores, see the diff, apply,
and undo with one step.

> **Preview.** This is a source preview (`v0.1.0-preview.0`). It requires macOS
> 14+, Xcode 16 (Swift 6), internet access and a DeepSeek API key. There is no
> signed `.app` download yet. See [Known limitations](#known-limitations) and
> [How to run](#how-to-run).

![Nucleus AI page: a monochrome glowing faceted agent in a cold graphite workspace, with the mode bar and parameter tray docked under the composer](docs/assets/nucleus-ai.webp)

## What makes it different

- **The model never edits pixels.** DeepSeek returns structured intent. The
  timeline engine validates it against invariants and applies typed operations
  atomically, with `expected_timeline_version`, rollback and one-step undo.
  Cloud models are non-deterministic; the edit transaction is not.
- **Candidates, not a black box.** Ask for up to three cuts, see their
  deterministic structural scores and diffs, optionally run a vision review,
  then apply the one you choose.
- **Search is part of editing.** The agent can call DeepSeek web search
  (through a restricted host tool) to research a product or a reference, then
  turn the result into timeline edits.
- **A real NLE underneath.** A native AVFoundation + Metal compositor, five
  work pages, more than 40 editing tools, colour/LUT/key/masks, keyframes,
  audio automation, subtitles, interchange and delivery checks. The AI is not a
  separate toy pipeline.

## The interface

The UI is a cold, dark instrument: near-black graphite surfaces, steel and
chrome hardware, ice-white accents and a strictly greyscale faceted agent.
Warm colour is reserved for real status warnings. The five workspaces keep
their pane layout and controls. On the AI page the conversation gets the full
width: the composer sits at the bottom, with the mode bar (模板 / 自由主题 /
剪辑指令 / 主题成片) directly beneath it and a collapsible parameter tray below
that — the same pattern as an agent harness. Template settings no longer ask
for a fixed duration; the planner sizes the cut from the imported material.
The **主题成片** mode uses only the footage, photos and music already imported
by the user: DeepSeek plans local shots and captions, the timeline engine
composes them, and no stock-media search or download is performed.

**Nucleus** is a canvas-drawn icosahedron with a steel calibration ring. It is
strictly black and white in every state: no tint, no colour chrome. It slowly
rotates and breathes, speeds up while the agent is working or streaming, dims
on an error without changing hue, pauses when the window is inactive or
scrolled out of view, and freezes to a composed still when Reduce Motion is
enabled. Only one orb is live at a time: the welcome hero before the first
request, then the header orb; secondary slots use the static facet mark.

**Only Cut (只剪这一段)** keeps the agent on one clip. Choosing the mode opens a
clip picker listing every clip on the current sequence with its track and real
times. Once a target is armed, only clip-scoped tools are exposed to the model,
and every tool call is checked against the target clip id before it reaches the
engine — splits, inserts, overwrites, deletes, ripple edits, track and marker
changes are rejected. The model cannot quietly walk outside the selection.

The images below are real captures at the app's minimum 1360×860 window using
demo data; DeepSeek is not connected in these captures.

| Project browser | Edit workspace |
|---|---|
| ![Graphite startup browser with Nucleus nameplate and contact-sheet recent projects](docs/assets/nucleus-browser.webp) | ![Edit workspace with graphite viewer, steel inspector and timeline](docs/assets/nucleus-edit.webp) |
| Colour | Delivery |
| ![Colour workspace with monitor glass, signal chain and real scopes](docs/assets/nucleus-color.webp) | ![Delivery page with ice-white export action and flight-log history](docs/assets/nucleus-deliver.webp) |

| Only Cut picker | Only Cut armed |
|---|---|
| ![Modal clip picker listing every clip on the current sequence with track and time](docs/assets/nucleus-onlycut.webp) | ![Agent page with Only Cut selected and the single target clip shown under the composer](docs/assets/nucleus-onlycut-armed.webp) |

| Theme reel settings |
|---|
| ![Theme reel mode with local-media, optional local music, caption mode, duration and reference-style controls under the composer](docs/assets/nucleus-theme.webp) |

## Requirements

- macOS 14 or newer, Apple Silicon Mac (the tested configuration)
- Xcode 16 with Swift 6
- Internet access
- A DeepSeek API key with available balance
- `xcodegen`, `uv`, and `swiftlint` for building from source. The author's
  repo-local toolchain is optional; if `tools/.toolchain/` is present,
  `source tools/env.sh` puts it on `PATH`. Otherwise install the three tools
  with any package manager, for example `brew install xcodegen uv swiftlint`.

The app's cloud path is **DeepSeek only** in this preview. Other provider
adapters exist in the code for CLI experiments but are hidden in the app and
unsupported.

## How to run

```bash
git clone https://github.com/Javier-Larry/multimodal-nle.git
cd multimodal-nle

# Optional: use the repo-local toolchain when present
source tools/env.sh

xcodegen generate
xcodebuild -project MultimodalNLE.xcodeproj -scheme MultimodalNLE \
  -destination 'platform=macOS' \
  -derivedDataPath tools/.cache/DerivedData build
open tools/.cache/DerivedData/Build/Products/Debug/MultimodalNLE.app
```

The app starts the Python sidecars with `uv run --project services/agent` and
`services/semantic`. `uv` downloads their locked environments on first use.
Local semantic analysis also downloads Whisper small and Chinese-CLIP weights
on first use. **Both happen over the network and may take a while.**

### Connect DeepSeek

1. Create an API key at <https://platform.deepseek.com/api_keys>.
2. Open the AI page (or the AI panel), open the settings gear, paste the key and
   press **验证并连接**.
3. The app makes one minimal request to verify the key and model. On success
   the key is stored in macOS Keychain and the AI surface is enabled. On
   failure the previous working connection (if any) is kept.
4. **断开并删除 key** removes the Keychain item and disables cloud calls.

The same DeepSeek key is used for text planning, the instruction tool loop,
the vision review, and DeepSeek web search. `deepseek-chat` is used for text
and tool calls. Requests that carry storyboard/draft frames are routed to
DeepSeek's vision model (`deepseek-flash`, as documented by DeepSeek at the
time of this preview). Sending nothing to DeepSeek happens until you verify a
key and send an instruction.

See [docs/PRIVACY.md](docs/PRIVACY.md) for exactly what is sent and when.

## A 60-second tour

1. Import a talking-head clip, some B-roll and a music track.
2. Open **AI 剪辑对话 → 剪辑指令** and ask for a 30-second review cut.
3. The agent searches if you allow it, plans, calls the shared typing tool set,
   and returns up to three candidates with structured scores.
4. Inspect a candidate, optionally run **视觉复审**, apply it, then undo once.
5. Export from the delivery page and run the delivery check (loudness, black
   frames, freeze, geometry, frame rate, ...).

The same typed tool surface is the authoritative edit API: 29 pure tools,
13 media tools and 2 restricted host tools (44 total, schema v7).

## What works

- **Timeline core**: exact rational time, multi-track sequences, trim / split /
  slide / slip / ripple, markers, track flags, nested sequence references,
  transforms, blend modes, transitions, speed, keyframes, audio automation,
  colour, LUTs, chroma key, masks, text and image layers, migration.
- **Editor**: five-page shell (剪辑 / 音频 / 调色 / 交付 / AI 对话), media pool, timeline
  with real thumbnails and audio peaks, viewer tools, inspector, scopes,
  project browser, autosave, export queue, relinking, help and onboarding.
- **AI**: DeepSeek theme and instruction planners, a server-validated edit plan
  compiler, media perception, streamed tool-call text, candidates, deterministic
  self-review and ranking, vision review, and a one-step undoable apply. The
  instruction agent has a read-only **先计划** mode (plan card, then
  **按计划开剪**), **开剪**, and **只剪这一段** (Only Cut) modes. Only Cut
  opens a clip picker and then enforces the target at the tool layer: only
  clip-scoped tools are exposed and every call must address the selected clip.
  Long tool traces compact old results locally, reporting compaction count and
  characters saved. **主题成片** turns a theme prompt into a cut from the
  project's existing visuals and an optional local music track: optional
  captions (auto / on / off), no soundtrack when none is selected, an editable
  cinematic look, a local history of successful generations, **应用并查看**
  (apply, switch to the edit page and play), and one-step apply/append. Theme
  generation is owned by the model, so switching pages does not cancel it.
- **Templates and automation**: review / vlog / tutorial / interview / promo
  templates, photo-first clips, typewriter titles, narration subtitles, music
  ducking, intro/outro, auto-cut by music beats, and local semantic
  transcript / B-roll retrieval. Preset duration is derived from the imported
  material instead of a fixed target.
- **Delivery**: H.264 / HEVC / ProRes export, platform presets, EBU R128
  loudness, video scopes, delivery checks, OTIO interchange and SRT/VTT
  subtitle export.
- **CLIs**: `nle-export`, `nle-tools`, `nle-autocut`, `nle-template`,
  `nle-agent`, `nle-narrative`, `nle-loudness`, `nle-media-tools`,
  `nle-interchange`, `nle-creative`, `nle-text3d`.

The implementing layers are `TimelineCore`, `EditTools`, `RenderPipeline`,
`AutoEdit`, `Interchange`, `MediaTools`, `AppUI`, and two Python sidecars
(`services/semantic`, `services/agent`). See `docs/spec/` for the contracts and
`docs/adr/` for decisions.

## Known limitations

- **DeepSeek only** in the app; there is no offline AI mode and no other cloud
  provider in the UI. The prompt and tool-call paths of the other adapters are
  unverified.
- **Source preview only.** No signed or notarised `.app`; Python sidecars,
  `uv` and the models are not bundled. The app locates its sidecars and caches
  relative to the source checkout.
- Vision requests need a DeepSeek vision-capable model. The default text model
  `deepseek-chat` is not sent images; the sidecar routes image-bearing requests
  to `deepseek-flash`.
- The agent edits an existing sequence. Creating or nesting sequences from the
  agent needs an explicit tool-schema change.
- **主题成片 is local-media only.** It does not search for or download stock
  footage or music. Import visuals first; music is optional — choose an
  imported track to add a soundtrack, otherwise the cut has no audio track.
  The automatic duration is based on the imported visual material (capped at
  120 seconds).
- Multi-template composition, style transfer, multi-speaker interviews and
  subtitles with word-level karaoke are not implemented yet. Tutorial steps use
  text markers with a fixed cadence fallback.
- The tool engine has no MCP/HTTP transport yet; it talks to the local sidecar
  over a Unix socket. There is no golden-file export comparison.

## Development

```bash
# Build and test the Swift packages
swift test --package-path packages/TimelineCore
swift test --package-path packages/EditTools
swift test --package-path packages/RenderPipeline
swift test --package-path packages/AutoEdit
swift test --package-path packages/Interchange
swift test --package-path packages/MediaTools
swift test --package-path packages/AppUI

# Python sidecars
(cd services/semantic && uv sync --locked && uv run pytest)
(cd services/agent && uv sync --locked && uv run pytest)
(cd services/semantic && uv run ruff check . && uv run mypy --strict .)
(cd services/agent && uv run ruff check . && uv run mypy --strict .)

# App and lint
xcodegen generate
xcodebuild -project MultimodalNLE.xcodeproj -scheme MultimodalNLE \
  -destination 'platform=macOS' -derivedDataPath tools/.cache/DerivedData test
swiftlint --strict
```

CI (`.github/workflows/ci.yml`) runs the seven Swift packages (including
`Interchange` and `MediaTools`) and both Python sidecars. A tag matching `v*`
creates a GitHub Release using the matching `CHANGELOG.md` section; release
assets are source archives only. See `CONTRIBUTING.md` for workflow details and
`AGENTS.md` for the architectural rules.

## Privacy

The app sends briefs, instructions, media catalogue information, transcripts
(when present), optional storyboard frames, and search queries to DeepSeek's
API using your key. Keys live in Keychain. Local analysis models run on your
machine. Read [docs/PRIVACY.md](docs/PRIVACY.md) before connecting a key.

## License

MIT. Bundled Twemoji stickers are CC-BY 4.0; see
`packages/AppUI/Sources/AppUI/Resources/Stickers/ATTRIBUTION.md` and
`THIRD_PARTY_NOTICES.md`.
