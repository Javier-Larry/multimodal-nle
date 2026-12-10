# ADR 0011 — Constant speed, transform keyframes, and audio shaping

Status: accepted
Date: 2026-12-10

## Context

M4.1 gave every clip a still transform, blend mode, and outgoing transition.
The model could describe *where* a clip sits and *how* it looks at rest, but not
how it changes over time, how fast it plays, or how loud it is. M5 adds the three
per-clip dimensions an editor expects before color and masks:

1. constant playback speed,
2. transform animation with easing,
3. gain, fades, and volume automation.

All three must survive split/trim and stay identical between preview and export,
without a schema migration or a second render path.

## Decision

### Model

- Add `Clip.speed: ClipSpeed`, an exact positive fraction normalized with gcd.
  `destRange.duration == sourceRange.duration / speed`; `Clip.init`, trim, and
  overwrite validate that ratio. `2x` and `3/2x` therefore never round.
- Add `Clip.animation: ClipAnimation?`, a set of per-property transform tracks.
  Times are clip-local **destination** time. Properties without a track fall
  back to the clip's still `transform`.
- Add `Clip.audio: ClipAudioSettings` with linear gain (`0...1`), head/tail
  fades, and optional volume keyframes. The effective envelope is
  `gain × fadeIn × fadeOut × automation`, clamped to `0...1`.
- Easing (`linear`, `easeIn`, `easeOut`, `easeInOut`) belongs to the keyframe at
  the start of an interval. Values hold before the first and after the last
  keyframe.
- All new fields are additive and omitted at their defaults. Schema stays v2;
  v1/v2 documents decode without migration.
- `Track` validates transition duration against adjacent **destination**
  durations, because a transition lives on the timeline, not in source media.

### Edit semantics

- Add `Project+Motion.swift` setters for speed, transform, animation, audio,
  and transition. Each setter rebuilds one clip and revalidates the track.
- Splitting, trimming, and ripple/overwrite window animation and audio
  automation: synthetic keyframes at the new boundaries hold the value at the
  cut. Speed changes remap keyframes through media time, so animation stays
  attached to the same source frames.
- A speed change that would overlap a neighbor or invalidate a transition is
  rejected; nothing is silently moved or shortened.
- Reverse and freeze are not represented. They need source-time remapping and
  are not negative/zero rates.

### Rendering

- `CompositionSegment` carries speed, animation, and audio. The flattening path
  maps source time through speed; render fields participate in segment merging.
- `AVCompositionBuilder` inserts a segment, then immediately calls
  `scaleTimeRange` on that insertion. Scaling later would shift every following
  segment. Audio uses the same scaling and the `.spectral` time-pitch algorithm.
- `RenderPlanBuilder` passes animation and clip start into each Metal layer.
  `MetalVideoCompositor` evaluates the transform at
  `compositionTime - clipStart` per frame and marks the instruction as
  tweening.
- Audio gain/fades/keyframes become `AVAudioMixInputParameters` volume ramps.
  Eased automation is subdivided into 16 linear ramps because `AVAudioMix`
  cannot express curves. Unity clips reset the input to 1 at their start so a
  previous clip's envelope cannot leak across a cut.
- Preview and export attach the same audio mix and pitch algorithm as they do
  the same video composition.
- `nle-export --project <file.mnle>` replays a saved document through this
  path, which makes the M5 demo and headless verification use product code.

### Explicit limits

- Speed is constant; ramps, reverse, and freeze are later.
- Only `ClipTransform` properties are animatable. Color, masks, text, and
  effects need a generalized property/keyframe model.
- A curve split by a razor is re-eased over the shortened interval; exact cubic
  subdivision is not implemented.
- Audio gain cannot exceed unity without a real DSP stage; `AVAudioMix` volume
  is linear and bounded.
- Audio transitions stay hard cuts.

## Consequences

- Every M5 edit is value-semantic and undoable by the existing project
  snapshot history; no new undo mechanism is required.
- Speed and animation do not change the compositor architecture: speed is
  handled in composition time, animation in the existing layer transform.
- Time remains exact rational data end to end; floats appear only at render
  boundaries (`CMTime`, Metal uniforms, audio ramps).
- The AI tool surface still needs `set_clip_speed`, `set_clip_animation`, and
  `set_clip_audio` entries plus schema/tests/prompt updates before agents can
  invoke M5 features.
