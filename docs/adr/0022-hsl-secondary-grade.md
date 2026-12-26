# ADR 0022 — HSL secondary grade as an additive clip field

Status: accepted
Date: 2026-12-20

## Context

The primary grade covered exposure, contrast, saturation, temperature, tint and
lift/gamma/gain, and the `ScopeAnalyzer`/`ShotMatcher` covered analysis and
matching. There was no way to isolate a colour region (skin, sky, a logo) for a
separate correction, which is a standard professional grading step. The model
also lacked motion/text tracking and a real loudness meter.

## Decision

- Add `Clip.secondaryGrade: ClipSecondaryGrade?` (nil by default, omitted from
  JSON). `ClipSecondaryGrade` stores an HSL qualifier (`hueCenter` 0...1,
  `hueWidth` 0...0.5, `softness` 0...0.25, saturation and luminance ranges,
  `invert`) plus a bounded `ClipColorGrade`. All fields validate; invalid values
  throw `invalidColor`. This is additive, not a schema-version bump.
- Nested sequence placements reject a secondary grade (the placement stays
  neutral, like every other render field). Split/trim/slip/speed/edit copies
  preserve the field.
- Render it in the existing Metal grade shader: the qualifier measures the
  pre-grade RGB converted to HSL, then mixes the secondary `graded_params`
  result by the qualifier mask. `ColorUniforms` grows 7 `float4` fields and
  `MetalFrameLayer`/`MetalTransitionFrame`/`CompositionSegment` carry the
  optional value. No new pass or render target.
- Motion tracking lives in `RenderPipeline` (`MotionTracker` with Vision
  object/face tracking, `TextTracker` producing ordinary `ClipAnimation`
  keyframes, `TextTrackingTargetResolver`). Results are plain keyframes, so
  unlike a live tracker they survive undo, trimming, speed remapping, and
  export with no render-path changes.
- Loudness measurement (`LoudnessAnalyzer`) implements EBU R128: K-weighting,
  400 ms blocks with 75% overlap, absolute -70 LUFS and relative -10 LU gates,
  3 s short-term LRA, sample peak and 4x windowed-sinc true peak. It measures
  only; positive gain still requires a real DSP stage per the audio invariant.
- Interchange (`packages/Interchange`) writes and reads OTIO JSON with a
  lossless `metadata.mnle` escape hatch and exports SRT/VTT subtitles. It is
  pure data over L1 with no new dependency.

## Consequences

- Old `.mnle` documents decode unchanged; clips without a secondary grade
  produce identical GPU uniforms (enabled flag 0).
- Secondary qualifier + polygon window combination, colour wheels, and
  automatic camera matching remain open; only the HSL qualifier ships here.
- Text tracking follows the largest detected face in the overlapping video clip;
  multiple targets, manual point targets, and mask-path tracking remain open.
- All new behaviour is covered by unit tests; tool schema v4 is unchanged.
