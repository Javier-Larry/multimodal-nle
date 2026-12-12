# ADR 0019 — User-keyed cloud planner, provider presets, and local fallback

Status: accepted
Date: 2026-12-12

## Context

P1/P2 made the editor auto-cut music and talking-head footage with deterministic
planners. The missing layer was creative planning from a short brief, plus a
safe way for users to bring their own LLM. Sending keys through the repo, a CLI
argument, or a log is unacceptable; the app also has to work without any key.

## Decision

- Add a second sidecar (`services/agent`) with the same Unix-domain-socket JSON
  pattern as the semantic sidecar. It owns provider HTTP calls and plan
  validation; it never reads or writes the timeline.
- Presets: OpenAI, Anthropic, DeepSeek, Gemini, and a custom OpenAI-compatible
  base URL. Model and base URL are editable; defaults are only defaults.
- The API key is supplied per `plan` request by the caller. The app reads it from
  **Keychain** (`com.multimodalnle.llm`, one account per provider) and keeps the
  non-secret settings in `UserDefaults`. The sidecar holds the key in memory for
  the request only; `nle-agent` reads it from an environment variable so it never
  appears in `ps` arguments. Missing keys are an explicit error, not a silent
  fallback.
- Vision: the sidecar extracts storyboard frames locally with PyAV and sends
  them inline (base64) to vision-capable models. Frames never cross the socket,
  satisfying the "IPC only carries paths/metadata/instructions" rule. A toggle
  disables images for text-only endpoints.
- The LLM returns a strict JSON plan (asset id, source-in seconds, duration
  seconds, optional music). The sidecar validates ids, bounds, and total
  duration, retries once with the error, then fails. Swift converts the plan to
  `EditPlan` with exact rational times; the existing deterministic compiler and
  gates still decide whether anything is applied.
- Local fallback: `ThemeMontagePlanner` uses the Chinese-CLIP index to rank
  scenes by a theme sentence and lays them out at the requested style/pacing.
  No key, no network, same compile/score/export path.
- In the app, the AI panel becomes functional: choose provider, enter a theme,
  generate, inspect the candidate score, and apply. Applying adds a sequence to
  the current project as one undo step; nothing is written before approval.
- The `agent-tools.yaml` schema stays at v4 (26 tools). The LLM planner is a
  separate planning contract; it does not mutate the timeline itself.

## Consequences

- **Local demo**: `p3-demo.mp4` (15 s, 20 shots, pacing 0.93) generated from the
  theme "蓝色 冷静 科技感" with no key, using cached Chinese-CLIP embeddings.
  Gates pass and the export probe passes.
- **Cloud path** was verified end to end against a local fake
  OpenAI-compatible endpoint: storyboard frames were sent, the plan came back,
  compiled, exported, and was correctly rejected by the pacing gate when the
  fake plan was badly paced. A real vendor key is only needed for real output.
- Keys are not in the repo, not in `.mnle`, not in reports, and not in logs.
- Users without a key still get a real local planner instead of a disabled shell.

## Explicit limits

- One plan per request; no candidate search, no streaming, no token accounting.
- Provider APIs change; presets record defaults at this date and are editable.
- The planner cannot edit an existing timeline yet; it writes a new sequence
  because the tool schema still lacks `create_sequence`/nested placement.
- Keychain access assumes an unsigned developer build; distribution signing and
  app-sandbox keychain groups are out of scope.
