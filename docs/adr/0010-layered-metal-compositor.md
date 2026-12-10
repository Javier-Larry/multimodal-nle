# ADR 0010 — Layered Metal compositor and render model

Status: accepted
Date: 2026-12-10

## Context

M4.0 proved the export path with `AVAssetExportSession`, but video was flattened
to one topmost-wins composition track. That made picture-in-picture, opacity,
blend modes, and transitions impossible, and the AVFoundation preset controlled
the final look. The next milestone needs one renderer for preview and export,
with a model that can describe a clip's picture independently from its timing.

## Decision

### Model

- Add `ClipTransform` (`positionX`, `positionY`, `scale`, `rotationDegrees`,
  `opacity`) and `ClipBlendMode` (`normal`, `add`, `multiply`, `screen`) to
  `Clip`. Both are omitted at their defaults, so v2 documents without them keep
  decoding.
- Add `Transition` (`crossDissolve`, `wipe`, `slide`, positive duration) as
  `Clip.transitionOut`, meaning the transition at the cut after that clip.
- `Track` validates that a transition is on a video track, that the next clip
  starts exactly at the cut, and that the duration does not exceed either
  adjacent source duration.
- Split keeps the transform and blend on both halves and moves `transitionOut`
  to the right half. Insert/overwrite create clips with defaults. Trim, slip,
  and slide preserve the fields; an edit that breaks transition adjacency is
  rejected.
- No schema version bump: the new fields are additive and defaulted.

### Composition and rendering

- `CompositionPlan.videoTracks` keeps one segment list per visible video track,
  in display order. `videoSegments` remains the old flattened view for
  compatibility but is not the render path.
- `AVCompositionBuilder` creates one composition video track per timeline video
  track. Each segment carries the clip transform, blend mode, transition, and
  the source track's preferred transform.
- A transition creates an extra composition track holding the outgoing clip's
  handle after the cut. The incoming clip stays on its base track. If the asset
  has no handle, the transition is skipped and the cut stays hard.
- `RenderPlanBuilder` slices the timeline at every clip and transition boundary
  and emits `MetalCompositionInstruction` objects. Layers are listed
  bottom-to-top; a transition replaces the incoming base layer for its interval.
- `MetalVideoCompositor` implements `AVVideoCompositing`; both `AVPlayerItem`
  and `AVAssetExportSession` use it. `MetalFrameRenderer` draws with a
  runtime-compiled Metal library into a BGRA pixel buffer. Blend modes map to
  Metal blend factors; transitions use a two-texture shader.
- Source orientation is applied from each track's `preferredTransform` when
  drawing a layer. Positions are normalized fractions of the render frame;
  positive Y is down.

### Explicit limits

- Transitions ignore per-clip transforms and assume full-frame clips.
- Transition source fitting uses the oriented aspect ratio but does not rotate
  the texture; 90° portrait sources need a follow-up.
- Audio transitions remain hard cuts until audio parameters land.
- Keyframes, speed changes, color, masks, and text are later milestones.
- Metal is required; there is no built-in compositor fallback.

## Consequences

- Preview and export share one render graph; a visual change cannot drift
  between them without changing the same compositor.
- Multiple video tracks now render as real layers, enabling PiP, opacity, and
  blend modes before keyframes exist.
- Transitions consume the outgoing handle and degrade to a cut instead of
  overlapping clips or inventing media.
- The render plan is still data-first: `CompositionPlan` and the transition
  build are testable without a Metal device; the shader path has synthetic
  pixel-buffer tests and an end-to-end export test.
- M5 can add keyframes and speed to `ClipTransform`/timing without replacing the
  compositor.
