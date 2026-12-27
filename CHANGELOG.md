# Changelog

Notable changes are documented here. This is a preview; the version is
`0.1.0-preview.0` and the interface may change.

## Unreleased

### Added

- `AutoCutOutcome.stopReason` explains why the bounded refinement search
  stopped (`gatesSatisfied`, `noImprovement`, or `refinementLimit`), and
  `AutoCutReport` records it as `stop_reason`.
- `AutoCutConfiguration.stopWhenGatesPass` (default `false`) lets callers stop
  at the first structurally passing candidate. The default keeps the existing
  quality search because the minimum pacing gate is lower than the observed
  slow-burn target.
- AI 剪辑指令 now has **先计划 / 开剪 / 只剪这一段** modes. Plan mode is
  read-only, exposes only `get_timeline` plus optional `web_search`, rejects
  mutating calls, and shows a plan card with **按计划开剪**; cut mode is the
  existing tool loop and candidate flow. **只剪这一段 (Only Cut)** opens a clip
  picker and enforces the selected target at the tool layer: only clip-scoped
  tools are exposed, every call must address the target clip id, and split,
  insert, overwrite, delete, track and marker tools are rejected before the
  engine runs. A missing or stale target is refused before the model is called.
- Template mode no longer imposes a fixed duration. `TemplatePlanner` derives
  the cut from the imported material (intro + outro + usable visual durations;
  photos keep their 3s import duration) when no target is supplied, and the app
  no longer passes a target. Free-theme mode keeps its explicit duration slider.
- The AI page adds **主题成片 (theme reel)**. It uses only the visuals and
  music already in the project: DeepSeek plans shots from the local media
  catalogue and writes captions, while `ThemeReelComposer` builds a normal
  editable `TemplatePlan`/`Sequence`. Captions can be auto / on / off (a pure
  scenery prompt may omit them). Local music is optional: with no track the cut
  has no audio track; a selected track must cover the cut. `ThemeReelLook`
  applies an editable look and short music
  fades. The candidate can be previewed, applied as a new sequence, appended,
  or discarded; undo/save/export use the existing paths. **No material is
  searched for or downloaded by this mode.** The automatic target follows the
  imported visual duration (capped at 120 seconds), and the dock exposes
  explicit 15–90 second targets.
- The AI page is now a harness-style single column: the conversation is
  full-width, the composer sits at the bottom, and the mode bar plus a
  collapsible parameter tray live directly under the composer instead of in a
  right sidebar.
- The edit-agent transcript now compacts old tool results and assistant prose
  locally when `contextCharacterBudget` is exceeded. The outcome, candidate
  cards, and plan cards report compaction count and characters saved.
- The app now has the **Nucleus** visual system: cold, near-black graphite
  surfaces, steel/chrome hardware, ice-white accents, shared design tokens, and
  a real 3D-projected glowing icosahedron agent that is strictly black and white
  in every state. The AI welcome state keeps its mode-aware starter prompts,
  which only prefill the composer and expand the parameter tray. The orb rotates
  and breathes with real idle/working/streaming/attention states (speed and glow
  only, never hue) and pauses off-screen or inactive.
- Project browser, all five workspaces, the AI side panel, settings, onboarding,
  help, text/sticker sheets and the custom AppKit timeline now share the same
  cold material and typography language. Real app captures live under
  `docs/assets/nucleus-*.webp`, including the Only Cut picker and armed state.

### Changed

- The timeline keeps its geometry and hit regions, but adopts the cold graphite
  palette, outlined track badges, cold focus selection and ice-white playhead.
- The project browser footer now describes the cloud-first product accurately
  (DeepSeek intent generation, deterministic local timeline execution). The
  preview hero calls out the Nucleus agent instead of showing a blank chat.
- Audio fader gain is displayed as 0–100% while still committing the same
  clamped linear value to the timeline.

### Fixed

- The colour page effect chain no longer lights the grade stage when no clip is
  selected.
- **主题成片** now owns its generation task on `TimelineDemoModel`, so switching
  pages does not cancel a running cut. Successful candidates are saved to a
  local history (last 12) with **查看 / 应用并查看 / 清空** actions; **应用并查看**
  applies the generated sequence, switches to the edit page and starts playback.
- **主题成片** text animation for very short subtitle pieces is clamped to the
  clip duration, with exact zero/duration endpoints for the first and last
  keyframes so a Double round-trip cannot exceed the clip; the look/music-fade
  polish is best-effort, so one invalid animation or audio parameter no longer
  fails the whole compile.
- **主题成片** no longer rejects a caption because its text is too long for
  the shot. Long lines are split into sequential subtitle clips inside the
  shot, so one verbose line cannot fail the whole generation.
- **主题成片** no longer fails with a generic `AgentClientError error 2` when
  the cloud shot planner cannot hit an exact duration sum. Automatic duration
  is rounded to whole seconds, and an invalid cloud visual plan now falls back
  to a deterministic local shot plan before captioning, look, compile and
  undo. Client/server errors now surface the real DeepSeek or sidecar message
  instead of Swift's generic enum description.

## [0.1.0-preview.0] - 2026-12-26

First public source preview.

### Highlights

- A DeepSeek-native AI surface: one verified DeepSeek connection drives theme
  planning, the instruction tool loop, streaming candidates, self-review, vision
  review and DeepSeek web search.
- A typed, versioned timeline: atomic plans, rollback, one-step undo and up to
  three scored candidates — the model never edits pixels directly.
- Native macOS editor: four work pages, layered Metal compositor, keyframes,
  colour / LUT / chroma key / masks, nested sequences, templates, subtitles,
  interchange and delivery checks.

### Changed

- The app now exposes DeepSeek only; legacy local, Ollama and third-party
  provider selections are migrated away and the provider pickers are removed.
- "Verify and connect" combines key verification and network consent. A failed
  verification keeps the previously working key.
- Image-bearing requests use DeepSeek's vision model (`deepseek-flash`) while
  text and tool-call turns use `deepseek-chat` (per DeepSeek's API docs at the
  time of the preview).
- README, privacy notes and support scope are rewritten for the online,
  DeepSeek-first preview.

### Added

- `check` method on the agent sidecar and `AgentClient.check` for a real
  one-request key verification; clearer 401 / 402 / 429 / 5xx / network errors.
- Shared AI settings between the AI page and the side panel.
- MIT license, changelog, privacy, contributing and security documents, and a
  tag-driven GitHub Release workflow.
- GitHub CI now covers all seven Swift packages, including `Interchange` and
  `MediaTools`.

### Fixed

- Fresh-clone tooling: wrappers fall back to normal system tools when the
  repo-local toolchain is absent, and the machine-specific Python symlink is no
  longer tracked.
- Missing agent/semantic sidecar and package-specific paths in CI.
- Export queue, autosave, missing-media relinking and project browsing in the
  app (from the existing working tree).

### Known limitations

See the README for the full list: source preview only (no signed app), DeepSeek
only, sidecars not bundled, no MCP transport, and no multi-template
composition yet.
