# ADR 0023 — Tool schema v5 and the media-aware tool layer

Status: accepted
Date: 2026-12-20

## Context

The user asked that every newly added professional/common feature be exposed
as a tool, not only as UI or a library API. `EditTools` is the pure-L1 agent
authority and must not import AVFoundation or Vision, while several features
(silence detection, loudness measurement, tracking) require media decoding.

## Decision

- Bump `docs/spec/agent-tools.yaml` to version 5 and add three pure-data tools
  executed by `EditTools`:
  - `set_clip_color_curves` (RGB tone curves, additive `ClipColorGrade.curves`)
  - `set_clip_mask_keyframes` (animated mask polygons, additive
    `ClipMask.keyframes`)
  - `set_clip_secondary_grade` (HSL secondary qualifier)
  The catalog now has 29 tools; `ToolCatalogTests` remains the drift gate.
- Add `packages/MediaTools` (`MediaToolEngine`, `MediaToolCatalog`,
  `nle-media-tools` CLI) for media-aware tools that share the same
  `expected_timeline_version` / `ToolResult` / structured-error contract:
  `remove_silence`, `normalize_clip_loudness`, `measure_loudness`,
  `measure_audio_levels`, `track_text`, `track_mask`, `track_targets`.
  Their authoritative entries live in the `media_tools:` section of
  `docs/spec/agent-tools.yaml` and in `docs/spec/media-tools.md`.
- Read-only media tools never increment the timeline version; mutating media
  tools are atomic and bump it once.
- Rendering additions stay additive: curves are baked to a 256x1 Metal lookup
  texture sampled in the existing grade shader; animated masks add boundaries
  at keyframe times and rasterize the evaluated polygon per instruction;
  transitions get equal-power audio crossfades in the existing audio mix.
- Loudness normalization applies attenuation only; positive gain is rejected
  with `invariant_violation` because `AVAudioMix` cannot boost.

## Consequences

- Existing v4 callers keep working; v5 only adds tools and properties.
- `EditTools` stays free of AVFoundation/Vision imports.
- `MediaTools` depends on TimelineCore, EditTools, RenderPipeline, and
  AutoEdit; its CLI reads/writes `.mnle` through RenderPipeline.
- Mask animation is keyframe-stepped at instruction boundaries (interpolated
  at keyframe times), not per-sample; tracking emits keyframes at the sampled
  frame rate so the result is smooth without adding a render-time tracker.
