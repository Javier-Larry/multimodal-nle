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
- AI 剪辑指令 now has **先计划 / 开剪** modes. Plan mode is read-only, exposes
  only `get_timeline` plus optional `web_search`, rejects mutating calls, and
  shows a plan card with **按计划开剪**; cut mode is the existing tool loop and
  candidate flow.
- The edit-agent transcript now compacts old tool results and assistant prose
  locally when `contextCharacterBudget` is exceeded. The outcome, candidate
  cards, and plan cards report compaction count and characters saved.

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
