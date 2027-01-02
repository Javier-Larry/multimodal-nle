# Nucleus Cut (Multimodal NLE)

**A DeepSeek-native, agent-operable video editor for macOS.** Tell the agent
what to cut: it can plan the edit, ask a clarifying question, and change a real
timeline through typed tools. Every edit is visible immediately and can be
undone in one step.

> **Preview.** This is a source preview (`v0.1.0-preview.0`). It requires macOS
> 26+, Xcode 26 (Swift 6.2), internet access and a DeepSeek API key. A local
> preview `.app` bundle and screenshots are attached to the GitHub release; it
> is ad-hoc signed, not notarised. See [Known limitations](#known-limitations)
> and [How to run](#how-to-run).

![Nucleus agent orb in its asking state: a hollow wireframe icosahedron glowing ice-blue on cold graphite](docs/assets/nucleus-orb-asking.webp)

## What makes it different

- **The model never edits pixels.** DeepSeek returns structured intent. The
  timeline engine validates it against invariants and applies typed operations
  atomically, with `expected_timeline_version`, rollback and one-step undo.
  Cloud models are non-deterministic; the edit transaction is not.
- **DeepSeek Harness in the app, editing the real timeline.** The AI page
  embeds the local DeepSeek Harness web workspace. It reaches the live timeline
  through a private MCP bridge exposing 78 typed tools (30 timeline, 13 media,
  2 restricted network tools and 12 local capability tools); sorting, trimming, speed, colour, LUTs,
  subtitles and their style all become atomic edits with
  `expected_timeline_version`. Every change is visible immediately in the
  editor, is persisted to the project/autosave, and can be undone in one step.
  Switching editor pages does not stop the Harness process or its conversation.
- **A real NLE underneath.** A native AVFoundation + Metal compositor, five
  work pages, more than 40 editing tools, colour/LUT/key/masks, keyframes,
  audio automation, subtitles, interchange and delivery checks. The AI is not a
  separate toy pipeline.

## The interface

The UI is a cold, dark instrument: near-black graphite surfaces, steel and
chrome hardware, ice-white accents and a strictly greyscale faceted agent.
Warm colour is reserved for real status warnings. The five workspaces keep
their pane layout and controls. On the AI page the embedded DeepSeek Harness
web workspace fills the area below the Nucleus header: you describe the result,
and the Harness agent decides whether to reply, ask a question, or call the
NLE timeline tools.

**Nucleus** is a hollow, wireframe-only projection of a glowing icosahedron:
only edges, vertex lights and soft bloom are drawn — face interiors stay
transparent. It breathes slowly while idle and turns rapidly while the agent is
thinking or streaming. The one colour state is **asking**: when the agent waits
for your answer or approval the wireframe turns cyan-blue. On error it dims and
settles; otherwise it stays strictly greyscale (R=G=B). It pauses when the
window is inactive or Reduce Motion is enabled. Only one orb is live at a time:
the welcome hero before the first request, then the header orb.

**Questions and approvals.** The embedded Harness shows its own conversation,
clarifying questions and tool approvals in the chat. Before a network tool
(restricted `terminal` download of a `.cube` LUT, or `web_search`) is available,
turn on **允许联网工具** in the AI header (off by default). Downloads are limited
to `curl`/`wget` into the project folder; shell commands, pipes and internal
networks are rejected. The agent works on the live project rather than a
detached candidate, so results are seen on the editor page immediately.

**Persistence and switching pages.** The Harness process, its session list and
the timeline bridge belong to the editor root view. Leaving the AI page hides
the web view without stopping the run; returning restores the same conversation.
Timeline changes are written to the open `.mnle` project when it has a saved
location (otherwise to the autosave copy), with one undo snapshot per AI edit.

The workspace images below are real captures of the current build touching an
isolated screenshot home so no personal session list is shown. Demo data is
used; no DeepSeek key is connected in these captures. The orb images are
rendered from the real `AgentOrbView` in its four states.

| Edit workspace | Embedded DeepSeek Harness workspace |
|---|---|
| ![Edit workspace with graphite viewer, steel inspector and timeline](docs/assets/nucleus-edit.webp) | ![Embedded DeepSeek Harness chat over the Nucleus workspace](docs/assets/nucleus-ai.webp) |
| Audio | Colour |
| ![Audio workspace with track list, mix panel and full-width timeline](docs/assets/nucleus-audio.webp) | ![Colour workspace with monitor glass, signal chain and real scopes](docs/assets/nucleus-color.webp) |
| Delivery | Project browser |
| ![Delivery page with ice-white export action and flight-log history](docs/assets/nucleus-deliver.webp) | ![Graphite startup browser with Nucleus nameplate and contact-sheet recent projects](docs/assets/nucleus-browser.webp) |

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
- Node `^24.22.3` or `>=26.13.1` for the embedded DeepSeek Harness runtime, plus
  `@deepseek-ai/dsh@0.4.0-rc.2` installed under `tools/.cache/dsh-npm-probe`.
  The release `.app` bundle already contains Node, Harness and the bridge helper;
  only building from source needs the npm runtime.
  `tools/package-app.sh` prints the exact `npm install` command if it is missing.

The app's cloud path is **DeepSeek only** in this preview. Other provider
adapters exist in the code for CLI experiments but are hidden in the app and
unsupported.

## How to run

```bash
git clone https://github.com/Javier-Larry/nucleus-cut.git
cd nucleus-cut

# Optional: use the repo-local toolchain when present
source tools/env.sh

# Build the local .app with Node, DeepSeek Harness and the nle-mcp helper
tools/package-app.sh
open tools/.cache/dist/MultimodalNLE.app
```

`tools/package-app.sh` builds Release, compiles `tools/agent-bridge/nle-mcp.swift`,
copies a compatible Node binary and the DeepSeek Harness `node_modules` into
`Contents/Resources/DSH`, and ad-hoc signs the result. It is a local development
bundle (Apple Silicon, macOS 26), not a notarised distribution. If the npm runtime
is missing, install it once with:

```bash
npm_config_cache="$PWD/tools/.cache/npm-dsh" npm install \
  --prefix "$PWD/tools/.cache/dsh-npm-probe" --omit=dev @deepseek-ai/dsh@0.4.0-rc.2
```

The app still starts Python sidecars where needed with `uv run --project
services/agent` and `services/semantic`; `uv` downloads their locked environments
on first use, and local semantic analysis downloads Whisper small and
Chinese-CLIP weights on first use. **That happens over the network and may take a
while.** The AI page itself talks to the embedded DeepSeek Harness web runtime
(see [ADR 0027](docs/adr/0027-embedded-deepseek-harness.md)); the old Swarm
core is only kept as library code and in tests.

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
3. The embedded DeepSeek Harness agent reads and edits the live timeline
   through the private MCP bridge using versioned typed tools. Each change is
   one undoable edit; the Harness workspace keeps its own conversation and
   approvals across editor page switches.
4. Watch the result on the editor page, undo in one step if it is not right,
   or continue the conversation in the AI page.
5. Export from the delivery page and run the delivery check (loudness, black
   frames, freeze, geometry, frame rate, ...).

The same typed tool surface is the authoritative edit API: 30 pure tools,
13 media tools, 2 restricted host tools and 12 app-local capability tools
(78 total, schema v8): timeline and media inspection, frame capture, project/sequence management, batch clip edits, undo/redo, layouts, sync, clip links, effect presets, word-by-word captions, Lottie overlays, and a built-in editing skill library.

## What works

- **Timeline core**: exact rational time, multi-track sequences, trim / split /
  slide / slip / ripple, markers, track flags, nested sequence references,
  transforms, blend modes, transitions, speed, keyframes, audio automation,
  colour, LUTs, chroma key, masks, text and image layers, migration.
- **Editor**: five-page shell (剪辑 / 音频 / 调色 / 交付 / AI 对话), media pool, timeline
  with real thumbnails and audio peaks, viewer tools, inspector, scopes,
  project browser, autosave, export queue, relinking, help and onboarding.
- **AI**: the AI page embeds the local DeepSeek Harness web workspace (Node +
  `@deepseek-ai/dsh@0.4.0-rc.2`, rendered in `WKWebView`). The bundled
  `nle-mcp` helper bridges Harness to the running app over a private Unix
  socket; pure timeline edits use `EditTools` with `expected_timeline_version`,
  atomic `ToolEngine` execution, immediate visibility in the editor and
  one-step undo; 13 media tools and 2 network-gated host tools are bridged
  alongside them — including editable visual effects, rich text, transcript
  captions/word removal, audio sync, speaker analysis and denoise-and-apply
  (78 total). A 能力中心 sheet on the AI page exposes local indexing,
  semantic search, timeline transcripts, HDR/HEVC Main10, FCPXML/XMEML, Lottie
  rendering, audio denoising, caption/word tools and audio/speaker analysis
  without a cloud model. The Harness process lives on the
  editor root view, so switching pages does not cancel its session or edits.
  Subtitle styling (`SubtitleStyle`, lower-third default) and the typed
  `insert_text_clip`/`set_clip_text` fields remain available to tools. The
  media tools (`MediaToolEngine`) and host `terminal`/`web_search` are bridged
  as well (57 total), with network tools gated by the AI header toggle. The
  older Swarm candidate/gate/history path is retained as library code but is
  not the active AI page runtime.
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
- **Local dev bundle only.** `tools/package-app.sh` produces an ad-hoc signed
  Apple Silicon `.app` that bundles Node, the DeepSeek Harness runtime and the
  `nle-mcp` helper; it is not notarised. Python sidecars, `uv` and the models
  are still not bundled and are located relative to the source checkout.
- **The AI agent works on an existing sequence.** Import media or open a
  project first; creating new sequences or nesting from the agent needs an
  explicit tool-schema change. The old template / free-theme / theme-reel / Only
  Cut modes are no longer exposed in the app; their libraries remain for CLIs
  and tests.
- **No live DeepSeek smoke in this environment.** The embedded DSH subprocess,
  tokenized loopback page and MCP bridge protocol are smoke-tested locally
  (`NLE_TEST_DSH=1`) and covered by stub tests, but a real key is required to
  verify a live cloud round trip.
- **Tool-schema gaps.** `insert_text_clip` accepts subtitle style but not a
  position; `set_clip_text` replaces the whole style object, so a content-only
  call falls back to defaults. Use `set_clip_transform` or resend the full
  style; a schema change needs an ADR and approval.
- Multi-template composition, style transfer, multi-speaker interviews and
  subtitles with word-level karaoke are not implemented yet. Tutorial steps use
  text markers with a fixed cadence fallback.
- The app's MCP bridge exposes all 44 typed tools. The Python agent sidecar
  remains for key verification and web search. There is no golden-file export
  comparison.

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

[![](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://github.com/deepseek-ai/deepseek-harness)
