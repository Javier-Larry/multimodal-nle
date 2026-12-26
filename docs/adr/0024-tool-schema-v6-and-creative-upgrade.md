# ADR 0024 — Tool schema v6, music structure, blueprints, review council, and delivery checks

Status: accepted
Date: 2026-12-26

## Context

The approved creative-editing upgrade (A–D) adds four capabilities on top of
the existing P1–P7 pipeline without changing `TimelineCore`, the `.mnle`
format, or any existing tool arguments:

- A: deterministic music-structure analysis (tempo, labeled sections with
  energy/confidence, phrase boundaries) usable by planners, evaluators, and
  agents.
- B: structural editing blueprints that express slot order, duration windows,
  anchors, and adjacent-asset variety without storing pixels or tool calls.
- C: a multi-perspective review council whose proposals are structured plans
  only, with a deterministic judge and safe fallback to local critics.
- D: an independent finished-file delivery check and semantic relevance reuse
  from the existing local Chinese-CLIP sidecar.

Constraints: no new third-party Swift/Python dependencies, no FFmpeg, cloud
calls only after explicit user opt-in, keys never written to projects/logs,
and every schema or tool-surface addition needs spec, implementation, tests,
prompt updates, and drift coverage.

## Decision

- Bump `docs/spec/agent-tools.yaml` to version 6 and add one read-only media
  tool, `analyze_music_structure`, executed by `MediaToolEngine`. The pure
  catalog stays at 29 tools; the media catalog grows to 13 tools, for 42 total.
  Read-only tools never check or increment `timeline_version`.
- A: `MusicStructure`, `MusicSection`, `MusicStructureError`, and
  `StructuralEvaluator` music metrics (`musicSectionAlignment`,
  `energyDensityFit`) live in `EditTools` as pure data. `MusicStructureAnalyzer`
  lives in `AutoEdit` (AVFoundation + Accelerate, deterministic 4/4 default).
  Low-confidence analysis is advisory, never a hard gate.
- B: `EditBlueprint`, `BlueprintSlot`, `BlueprintAnchor`, and
  `StructuralEvaluator.blueprintConformance` live in `EditTools`. Findings use
  stable codes (`blueprint_missing_slot`, `blueprint_order`,
  `blueprint_duration`, `blueprint_anchor`, `adjacent_repeat`). Planners attach
  blueprints to creative concepts (6 archetypes), content templates (5 kinds),
  and optionally instruction-agent requests; blueprints are never serialized
  into `.mnle` or applied as edits by themselves.
- Raise `EditScore.evaluatorVersion` to 3. Add optional
  `music_section_alignment`, `energy_density_fit`, and `blueprint_fit` fields.
  All report JSON changes are additive/optional so older reports still decode.
- C: `CreativeCouncil` in `AutoEdit` runs deterministic local critics by
  default. When explicitly enabled with a configured provider, it calls the
  agent sidecar's narrow `council` method: perspectives produce validated plan
  payloads (`LLMPlanPayload` only, no tool calls), peers rank proposals blindly,
  and a deterministic judge compiles and evaluates each proposal using the
  normal compiler/evaluator. Self-reported scores and peer rankings never enter
  the deterministic score; invalid proposals are counted and dropped; failures
  or empty results fall back to local critics while preserving dissent,
  divergence, and usage. The sidecar validates and retries/falls back, never
  mutates a timeline.
- Add `LLMProviderKind.ollama` (default `http://localhost:11434/v1`, default
  model `llama3.2`, `needsKey == false`, loopback-only by default). Ollama needs
  no key and never auto-downloads or installs models. The app persists an
  explicit `cloudEnabled` consent toggle (default off); cloud providers and
  non-loopback Ollama URLs stay unavailable until it is enabled. Keys live in
  Keychain or are read per request from an environment variable in the CLIs.
- D: `DeliveryCheck` in `AutoEdit` checks rendered files independently:
  readability, track presence, duration/width/height/frame rate, sampled black
  and frozen frames, EBU R128 integrated loudness/true peak, and optional
  silence detection. Errors fail delivery; warnings are reported without
  failing. Legacy `ExportProbe`/`ExportProbeResult` remain compatible.
- Semantic relevance reuses the existing semantic sidecar `search` method and
  `SemanticMatch` vectors normalized as `(cosine + 1) / 2`; sidecar
  unavailability returns `nil` and never blocks a cut.
- Not adopted: CouncilKit, spfk-tempo, MLX, SigLIP2 CoreML, and
  AVVideoPerformanceMetrics. Apple Music Understanding is only reserved as a
  future macOS 27 adapter target, not implemented now.

## Consequences

- Existing v5/v4 callers keep working; v6 only adds a read-only tool and
  optional additive output fields.
- `EditTools` stays free of AVFoundation/Vision/model imports; the music
  analyzer, council orchestration, delivery check, and semantic relevance live
  in `AutoEdit`/`MediaTools`/`RenderPipeline` as appropriate.
- All new behavior is covered by unit tests plus goldens for report
  compatibility where applicable; schema drift tests cover the 29-tool pure
  catalog and media-tool catalog updates.
- Privacy remains explicit: local and loopback paths work without consent;
  remote providers require the persisted app toggle or explicit CLI flag/key.
- `TimelineCore` data model and `.mnle` serialization are unchanged.
