# Multimodal NLE

**A DeepSeek-native, agent-operable video editor for macOS.** Tell the agent
what to cut: it can search the web, plan the edit, and change a real timeline
through typed tools. Review candidates and their scores, see the diff, apply,
and undo with one step.

> **Preview.** This is a source preview (`v0.1.0-preview.0`). It requires macOS
> 26+, Xcode 26 (Swift 6.2), internet access and a DeepSeek API key. There is no
> signed `.app` download yet. See [Known limitations](#known-limitations) and
> [How to run](#how-to-run).

![Nucleus agent orb in its asking state: a hollow wireframe icosahedron glowing ice-blue on cold graphite](docs/assets/nucleus-orb-asking.webp)

## What makes it different

- **The model never edits pixels.** DeepSeek returns structured intent. The
  timeline engine validates it against invariants and applies typed operations
  atomically, with `expected_timeline_version`, rollback and one-step undo.
  Cloud models are non-deterministic; the edit transaction is not.
- **One agent, one conversation.** Sorting, trimming, speed, colour, LUT
  downloads, subtitles and their style all go through the same DeepSeek agent
  loop. It can ask you a question, request approval before a network tool, or
  edit directly. Nothing reaches the timeline until you press **应用并查看**;
  the result shows a deterministic structural check, can be undone in one step,
  and every completed run is kept in local history.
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
width, capped at 860pt, with one composer at the bottom. There are no editing
"modes" to choose and no parameter tray: you describe the result, and the agent
decides whether to reply, ask a question, or call tools.

**Nucleus** is a hollow, wireframe-only projection of a glowing icosahedron:
only edges, vertex lights and soft bloom are drawn — face interiors stay
transparent. It breathes slowly while idle and turns rapidly while the agent is
thinking or streaming. The one colour state is **asking**: when the agent waits
for your answer or approval the wireframe turns cyan-blue. On error it dims and
settles; otherwise it stays strictly greyscale (R=G=B). It pauses when the
window is inactive or Reduce Motion is enabled. Only one orb is live at a time:
the welcome hero before the first request, then the header orb.

**Questions and approvals.** When the agent needs a choice it shows a card with
suggested options, free text and "skip". Before a network tool (`terminal`
download of a `.cube` LUT, or `web_search`) runs, a card explains the exact
command or query and asks for one-time approval; refusing returns a structured
`user_denied` result to the model without executing anything. Network tools are
hidden from the model until you turn the globe toggle on.

**Seeing the result.** Every completed run is a candidate: the card shows the
agent's summary and deterministic structural findings, with **应用并查看**,
**仅应用** and **丢弃**. Applying switches to the edit page, starts playback
and pushes one undo snapshot. Runs you apply are stored locally (last 20) and
reachable from the header clock or the welcome hero; stored records carry the
full project snapshot so they can be re-applied later. Runs that were never
applied are not added to history.

The workspace images below are real captures at the app's minimum 1360×860
window using demo data; DeepSeek is not connected in these captures. The orb
images are rendered from the real `AgentOrbView` in its four states.

| Project browser | Edit workspace |
|---|---|
| ![Graphite startup browser with Nucleus nameplate and contact-sheet recent projects](docs/assets/nucleus-browser.webp) | ![Edit workspace with graphite viewer, steel inspector and timeline](docs/assets/nucleus-edit.webp) |
| Colour | Delivery |
| ![Colour workspace with monitor glass, signal chain and real scopes](docs/assets/nucleus-color.webp) | ![Delivery page with ice-white export action and flight-log history](docs/assets/nucleus-deliver.webp) |

| Agent orb · working | Agent orb · streaming | Agent orb · asking | Agent orb · attention |
|---|---|---|---|
| ![Hollow monochrome wireframe icosahedron slowly turning while working](docs/assets/nucleus-orb-working.webp) | ![Hollow monochrome wireframe icosahedron rotating fast while streaming](docs/assets/nucleus-orb-streaming.webp) | ![Hollow wireframe icosahedron in ice-blue during a question or approval](docs/assets/nucleus-orb-asking.webp) | ![Hollow monochrome wireframe icosahedron after an error](docs/assets/nucleus-orb-attention.webp) |

## Requirements

- macOS 26 or newer, Apple Silicon Mac (the tested configuration)
- Xcode 26 with Swift 6.2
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

The app uses a vendored copy of the Swarm agent runtime (see
[ADR 0026](docs/adr/0026-swarm-agent-rebuild.md)); its lean core is compiled
into `AutoEdit`, so no remote Swift package is fetched during builds.

### Connect DeepSeek

1. Create an API key at <https://platform.deepseek.com/api_keys>.
2. Open the AI page, open the settings gear, paste the key and press
   **验证并连接**.
3. The app makes one minimal request to verify the key and model. On success
   the key is stored in macOS Keychain and the AI surface is enabled. On
   failure the previous working connection (if any) is kept.
4. **断开并删除 key** removes the Keychain item and disables cloud calls.

The same DeepSeek key is used for the agent tool loop and DeepSeek web search.
`deepseek-chat` is used for text and tool calls. Nothing is sent to DeepSeek
until you verify a key and send an instruction.

See [docs/PRIVACY.md](docs/PRIVACY.md) for exactly what is sent and when.

## A 60-second tour

1. Import your footage, photos and (optionally) a music track.
2. Open the **AI** page and describe the cut in one sentence — for example
   "以海洋为主题，按从平静到壮阔重排镜头，30 秒，冷青色调，字幕放底部小字".
3. The agent reads the timeline and media facts, asks when it needs a
   decision, calls the typed tools, checks its own result with the
   deterministic gate and repairs it when possible.
4. Review the candidate card, press **应用并查看**, watch it, undo once if it
   is not right, or leave a follow-up instruction in the same conversation.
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
- **AI**: one DeepSeek agent loop on a vendored Swarm core. It reads the
  timeline, media facts, transcripts and (when available) semantic scene
  labels; exposes the 44 typed tools plus `ask_user`, restricted `terminal`
  download and `web_search`; streams text, tool steps and structural review
  feedback; asks for approval before any network tool; and returns a candidate
  with a deterministic gate report, one-step undoable apply, local history and
  a follow-up conversation. Subtitles written by the agent are grounded in the
  shots' actual descriptions/transcripts, styled through the typed
  `insert_text_clip`/`set_clip_text` fields (font, size, colour, stroke,
  background, lower-third position) and rendered by the same compiler used by
  templates. Screenshot/frame-based vision review is no longer part of the
  default UI path.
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
- **The AI agent works on an existing sequence.** Import media or open a
  project first; creating new sequences or nesting from the agent needs an
  explicit tool-schema change. The old template / free-theme / theme-reel / Only
  Cut modes are no longer exposed in the app; their libraries remain for CLIs
  and tests.
- **No live DeepSeek smoke in this environment.** The agent loop, approval and
  cancellation paths are covered by scripted/provider-stub tests only; a real
  key is required to verify the live cloud round trip.
- **Tool-schema gaps.** `insert_text_clip` accepts subtitle style but not a
  position; `set_clip_text` replaces the whole style object, so a content-only
  call falls back to defaults. Use `set_clip_transform` or resend the full
  style; a schema change needs an ADR and approval.
- Multi-template composition, style transfer, multi-speaker interviews and
  subtitles with word-level karaoke are not implemented yet. Tutorial steps use
  text markers with a fixed cadence fallback.
- The tool engine has no MCP transport yet; the app talks to the local agent
  sidecar over a Unix socket for web search and key verification. There is no
  golden-file export comparison.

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
