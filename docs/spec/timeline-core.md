# Timeline Core (L1) — v0 spec

Status: M7 implemented, schema v3. `RationalTime`, `TimeRange`, the
`Project`/`Sequence`/`Track`/`Clip`/`Marker` model, constant speed, transform
keyframes, audio gain/fades/automation, color grade, `.cube` LUT references,
chroma key, HSL secondary grade, RGB tone curves, polygon masks with path
keyframes, still/text sources, nested sequences, trim/insert/overwrite/ripple,
razor split, slide, slip, markers, multi-track ordering, track flags, and undo
are implemented. Arbitrary effect
graphs and qualifier/window combinations are not.

L1 is a pure Swift package. It must not import SwiftUI, AppKit, AVFoundation,
CoreMedia, Metal, or any third-party package. It is the only layer an agent may
mutate through the tool protocol.

## Time

- All timeline times use `RationalTime`: `{ num: Int64, den: Int64 }`.
- `den > 0`; normalize with gcd after every operation. Zero is canonical `0/1`.
- Arithmetic checks overflow and throws a typed error instead of trapping.
- Never store timestamps as `Double`, `Float`, or seconds.
- All ranges are half-open: `[start, end)`. `duration == end - start`.
- L2 converts `RationalTime` to/from `CMTime` at the AVFoundation boundary.

### Swift surface (implemented)

- `RationalTime(num:den:) throws(RationalTimeError)` rejects `den <= 0` with
  `.nonPositiveDenominator`.
- `+`, `-`, and unary `-` throw `.overflow` when an intermediate product or the
  result cannot fit in `Int64`. Inputs are reduced to the lcm denominator
  before cross-multiplication.
- Comparison uses exact 128-bit cross products, so it never overflows or
  throws; this is required by `Comparable` and range checks.
- `Codable` encodes exactly `{ "num": ..., "den": ... }` and revalidates on
  decode.
- `TimeRange(start:end:) throws(TimeRangeError)` requires `start <= end`, allows
  the empty range, and precomputes `duration`. It throws `.overflow` if
  `end - start` does not fit.
- `TimeRange.contains(_:)` treats `start` as included and `end` as excluded.

Arithmetic throws on intermediate overflow rather than performing a wider
reduction; a result that only fits after such a reduction is rejected. This is
deliberate for v0: it is deterministic and never silently loses precision.

## Identity

`AssetID`, `SequenceID`, `TrackID`, and `ClipID` are UUID-backed opaque types.
Never use an array index as identity. IDs survive edits, undo, serialization, and
agent calls.

- Each ID is a distinct Swift type; a `ClipID` cannot be passed where a
  `TrackID` is expected.
- IDs are generated on creation and never reused.
- JSON encodes an ID as a lowercase UUID string; decoding accepts any valid UUID
  spelling.

`TransitionID` and `EffectID` are deferred together with those objects.

## Model (v0)

```text
Project
  schemaVersion: Int (must be 3; v1/v2 input is migrated)
  frameRate: RationalTime       // default for every sequence
  sequences: [Sequence]

Sequence
  id: SequenceID
  name: String
  frameRate: RationalTime?      // nil inherits Project.frameRate
  tracks: [Track]               // display order; video earlier = on top
  markers: [Marker]             // optional, omitted when empty

Track
  id: TrackID
  kind: video | audio
  name: String                  // optional, omitted when empty
  isMuted: Bool = false
  isHidden: Bool = false
  isLocked: Bool = false
  clips: [Clip]                 // ordered by destRange.start

Clip
  id: ClipID
  assetID: AssetID
  sourceKind: video | image | text | sequence // video by default, omitted in JSON
  text: ClipText?               // only for text sources
  nestedSequenceID: SequenceID? // only for sequence sources
  sourceRange: TimeRange        // range inside the asset; stills mirror duration
  destRange: TimeRange          // range on the sequence timeline
  audioMode: embedded | muted   // embedded by default, omitted in JSON
  speed: ClipSpeed = 1          // exact positive rational, omitted at 1
  transform: ClipTransform      // identity by default, omitted in JSON
  blendMode: normal | add | multiply | screen
  transitionOut: Transition?    // at the cut after this clip
  animation: ClipAnimation?     // transform keyframes, omitted when nil
  audio: ClipAudioSettings      // unity by default, omitted at unity
  color: ClipColorGrade         // identity by default; optional RGB curves inside
  lut: ClipLUT?                 // external .cube reference, omitted when nil
  chromaKey: ClipChromaKey?     // omitted when absent
  secondaryGrade: ClipSecondaryGrade? // HSL qualifier + bounded grade, omitted when absent
  masks: [ClipMask]             // empty by default, omitted in JSON

ClipSpeed
  num: Int64 > 0
  den: Int64 > 0                // normalized by gcd; 3/2 is 1.5x

ClipTransform
  positionX: Double = 0         // fraction of render width, positive right
  positionY: Double = 0         // fraction of render height, positive down
  scale: Double = 1             // > 0
  rotationDegrees: Double = 0   // clockwise
  opacity: Double = 1           // 0...1

ClipAnimation
  tracks: [TransformTrack]      // one track per property, non-empty

TransformTrack
  property: positionX | positionY | scale | rotationDegrees | opacity
  keyframes: [TransformKeyframe] // strictly increasing time, non-empty

TransformKeyframe
  time: RationalTime >= 0       // clip-local destination time
  value: Double                 // finite; scale > 0, opacity 0...1
  easing: linear | easeIn | easeOut | easeInOut  // curve to the next key

ClipAudioSettings
  gain: Double = 1              // 0...1 linear; omitted at 1
  fadeIn: RationalTime = 0      // <= clip destination duration
  fadeOut: RationalTime = 0     // <= clip destination duration
  volumeKeyframes: [AudioKeyframe] // optional automation, omitted when empty

AudioKeyframe
  time: RationalTime >= 0       // clip-local destination time
  gain: Double                  // 0...1 linear
  easing: linear | easeIn | easeOut | easeInOut

ClipText
  content: String               // 1...2000 characters
  fontName: String?             // nil = Helvetica
  fontSize: Double              // 0.02...0.4 of render height
  color: ClipColorRGB
  alignment: left | center | right
  strokeWidth: Double           // 0...0.1
  strokeColor: ClipColorRGB
  backgroundColor: ClipColorRGB?
  backgroundOpacity: Double     // 0...1
  gradientEndColor: ClipColorRGB? // optional linear gradient end
  verticalAlignment: top | center | bottom
  backgroundCornerRadius: Double // 0...1, fraction of text height
  backgroundPadding: Double      // 0...1
  shadowColor: ClipColorRGB      // default black
  shadowOpacity: Double          // 0...1
  shadowBlur: Double             // >= 0
  shadowOffsetX: Double          // normalized
  shadowOffsetY: Double          // normalized
  lineSpacing: Double            // >= 0
  kerning: Double                // letter spacing

ClipEffects (optional, default [])
  effects: [ClipEffect]          // ordered chain, at most 16
  ClipEffect: kind (blur | sharpen | glow | vignette | grain | pixelate | halftone | edge | chromaticAberration) + bounded numeric parameters

ClipColorGrade
  exposure: Double = 0          // -4...4 stops
  contrast: Double = 0          // -1...1
  saturation: Double = 1        // 0...2
  temperature: Double = 0       // -1...1, positive warms
  tint: Double = 0              // -1...1
  lift: ColorGradeRGB = 0       // -1...1 per channel
  gamma: ColorGradeRGB = 1      // 0.2...4 per channel
  gain: ColorGradeRGB = 1       // 0...4 per channel

ColorGradeRGB
  red: Double
  green: Double
  blue: Double

ClipLUT
  path: String                  // absolute path to a .cube file
  gridSize: Int                 // 2...64; must match LUT_3D_SIZE
  strength: Double = 1          // 0...1 blend against the graded picture

ClipColorRGB
  red: Double                   // 0...1
  green: Double                 // 0...1
  blue: Double                  // 0...1

ClipChromaKey
  keyColor: ClipColorRGB = green
  tolerance: Double = 0.2       // 0...1 Cb/Cr distance that is fully keyed
  softness: Double = 0.1        // 0...1 width of the matte transition
  spill: Double = 0.5           // 0...1 despill strength

ClipMask
  id: MaskID
  points: [MaskPoint]           // 3...256; closed polygon
  feather: Double = 0           // 0...0.5 normalized edge width
  isInverted: Bool = false
  smoothing: Double = 0         // 0...1; Chaikin corner cutting (bezier-like)

MaskPoint
  x: Double                     // 0...1 normalized clip coordinate
  y: Double                     // 0...1, top-down
  inHandle: MaskHandle?         // cubic control offset into this vertex
  outHandle: MaskHandle?        // cubic control offset out of this vertex

MaskHandle
  dx: Double                    // -0.5...0.5 normalized frame width
  dy: Double                    // -0.5...0.5 normalized frame height

Transition
  kind: crossDissolve | wipe | slide
  duration: RationalTime        // > 0, <= both adjacent destination durations

Marker
  id: MarkerID
  time: RationalTime
  name: String
  color: blue | green | orange | red | purple
```

Deferred until the first feature that needs them: `Bin`/asset registry,
arbitrary effect node graphs, qualifier/window grading, animated mask paths,
bezier handles, text, and speed ramps. L1 stores only `AssetID`; the App/L2 asset
resolver owns file URLs, bookmarks, and media metadata. A LUT stays a path plus
a grid size because L1 must not read files.

Public initializers and JSON decoders both validate the invariants below. There
is no public path that constructs an invalid model value.

### Frame rate

- `Project.frameRate` is required and is the default for new sequences.
- `Sequence.frameRate` is an optional override; `nil` means inherit.
- Both must be strictly positive.
- v0 reuses `RationalTime` as the exact rational value (for example
  `{ "num": 30000, "den": 1001 }`). A dedicated `FrameRate` type can replace it
  later with a migration.

### Embedded audio

- A video clip keeps the audio that came with its asset by default
  (`audioMode: embedded`). Importing a video therefore keeps its sound.
- `audioMode: muted` drops the asset's audio for that clip; the picture is
  unaffected. The field is omitted when it is `embedded`, so v1/v2 documents
  decode unchanged.
- Audio clips on audio tracks stay independent; there is no link ID in v2.
  Moving or trimming a video clip moves its embedded audio automatically.
- A video track's `isMuted` flag mutes the embedded audio of all its clips.
  `isHidden` only hides the picture.
- Track name, mute, hide, and lock flags survive every clip edit. Rebuilding a
  track must never reset them.

### Nested sequences

- A `sequence` clip references another sequence in the same project through
  `nestedSequenceID`. `sourceRange` is a window inside the child sequence and
  `destRange` places that window on the parent timeline. Trimming a nested clip
  changes only the window; the child sequence is untouched.
- The child's visible video tracks expand in place, preserving top-first order
  between the surrounding parent tracks. Child audio tracks and embedded audio
  mix into the parent; `audioMode: muted` on the nested clip drops all of it.
- The project root rejects references to missing sequences, cycles, nesting
  deeper than `Project.maxNestingDepth` (8), and source windows outside the
  child's duration. A sequence's duration is the furthest clip end on any
  track.
- A nested clip is a placement handle in v3: speed stays normal, and transform,
  animation, blend, transition, color, LUT, chroma key, and masks stay at their
  defaults. Those edits belong to the child sequence. This is validated, not
  silently ignored.
- Transitions inside a child render when both sides of the cut are fully inside
  the nested window; a window cut through a transition drops that transition.
- `Project.rootSequenceID` returns the first sequence no clip references so the
  app opens the top-level timeline rather than an arbitrary child.

### Speed

- `ClipSpeed` is an exact positive fraction (`num/den`), normalized with gcd.
  There is no floating-point rate in the model, so `2x` and `3/2x` produce exact
  destination durations.
- `destRange.duration == sourceRange.duration / speed`. `Clip.init` validates
  this ratio; trim and overwrite also reject a destination that does not match.
- Speed changes keep the source window fixed and rewrite `destRange`. If the new
  duration would overlap a neighbor or invalidate a transition, the edit is
  rejected rather than silently moving neighbors.
- Reverse and freeze are not represented. They require a different source-time
  mapping and arrive with time remapping, not as negative/zero rates.

### Transform keyframes

- `transform` is the still value used when a property has no keyframe track.
  Each `TransformTrack` overrides one property at clip-local destination time.
- Values hold before the first keyframe and after the last keyframe. Easing
  belongs to the starting keyframe of each interval; the final keyframe's easing
  is unused.
- Keyframe times must be strictly increasing and no later than the clip's
  destination duration. Each property appears at most once per clip.
- Splitting, trimming, and ripple/overwrite around a clip window the animation:
  a synthetic keyframe is inserted at each new boundary with the interpolated
  value, so the visible value at the cut is preserved. Curves that span a cut are
  re-eased over the shortened interval; exact cubic subdivision is a later
  refinement.
- Changing speed remaps keyframes through media time, so the animation stays
  attached to the same source frames.

### Audio shaping

- `ClipAudioSettings` applies to the clip's own audio (embedded video audio or
  an audio-track clip). Gain is a linear multiplier in `0...1`; positive dB
  boost needs a real DSP stage and is deferred.
- Fades are clip-local destination durations at the head and tail. The effective
  envelope is `gain × fadeIn × fadeOut × volumeAutomation`, clamped to `0...1`.
- Volume keyframes interpolate like transform keyframes and hold at the ends.
- Splitting and trimming window fades and automation like transform keyframes.
  Speed changes rescale their times through media time.

### Render fields

- `blendMode` controls how the layer is composited over the layers below it.
- `transitionOut` sits at the cut after a clip. It requires the next clip on the
  same video track to start exactly at this clip's `destRange.end`, and its
  duration cannot exceed either adjacent destination duration. Audio tracks
  cannot carry transitions.
- L1 validates the model. L2 may shorten a transition to the outgoing asset's
  available handle; if there is no handle, the cut stays a hard cut.
- Transitions are visual; audio stays a hard cut. Per-clip transforms are
  ignored during the transition interval.

## Edit semantics

Every edit returns a new immutable `Project` (value semantics, CoW). Never
mutate a project in place.

- **insert**: place a clip at a destination time; shift later clips on that
  track to the right by the inserted duration. A clip spanning the insertion
  point is split; the left part keeps its ID and the right part gets a new ID.
- **overwrite**: replace the destination range; split or trim overlapping
  clips as needed. Later clips do not move. A split's left part keeps its ID
  and its right part gets a new ID; a clip trimmed only at its start keeps its
  ID.
- **ripple**: remove a destination range and close the gap on that track.
  Clips after the range shift left. A clip split by the range leaves two
  adjacent parts: left keeps its ID, right gets a new ID. Linked-track ripple
  is out of scope for v0.
- **trim**: the caller supplies the new `sourceRange` and `destRange`; their
  durations must stay in the clip's speed ratio. The clip keeps its ID, asset,
  sequence, and track. Keyframes, fades, and volume automation are windowed to
  the surviving media. If the new destination overlaps a neighbor, reject
  instead of trimming the neighbor implicitly. v0 does not choose a trim anchor;
  the caller decides where the clip sits on the timeline. Trim does not split a
  clip.
- **razor/split**: split one clip at a point strictly inside its destination
  range. The left part keeps the original `ClipID`; the right part always gets
  a fresh ID. Source and destination ranges split at the same media offset
  (through the clip's speed). Keyframes and audio envelopes are windowed so both
  parts keep the value at the cut. Points on a boundary or outside the clip are
  rejected.
- **slide**: move a clip along the timeline by rewriting only `destRange`; the
  source window and duration stay unchanged. A slide that would overlap a
  neighbor is rejected; v0 never pushes neighbors.
- **slip**: shift the source window inside a clip while `destRange` stays put.
  The source window must stay at or after zero; when the caller supplies the
  asset duration, it must also stay inside the asset. L1 stores no asset
  metadata, so the caller passes that bound explicitly.
- **speed**: rewrite the playback rate while keeping `sourceRange`; recompute
  `destRange` and remap keyframes, fades, and volume automation through media
  time. Reject if the new end overlaps a neighbor or invalidates a transition.

Insert, overwrite, and ripple target one track, addressed by `SequenceID` plus
`TrackID`; track IDs are only unique within a sequence. Trim, split, slide, and
slip address a clip by `ClipID` because clip IDs are globally unique.

Every clip edit is rejected with `trackLocked(TrackID)` when the target track is
locked. Markers are sequence metadata and are not affected by track locks.

## Multi-track ordering

`Sequence.tracks` is the display order. For video, earlier tracks render on top
of later tracks; L2 currently flattens visible layers with topmost-wins
semantics and preserves gaps. Hidden video tracks are skipped. Audio tracks all
mix; muted tracks are skipped. Adding a video track inserts it at index 0;
adding an audio track appends it. Removing a track with clips is rejected with
`trackNotEmpty(TrackID)`.

Markers are metadata on a sequence. Adding or removing one never changes clip
layout; marker IDs are unique within a sequence and survive every clip edit.

### Swift surface (implemented)

```swift
try project.trimmingClip(
    clipID,
    sourceRange: newSourceRange,
    destRange: newDestRange
)
try project.insertingClip(
    assetID: assetID,
    sourceRange: sourceRange,
    at: destination,
    in: sequenceID,
    track: trackID
)
try project.overwritingClip(
    assetID: assetID,
    sourceRange: sourceRange,
    destRange: destRange,
    in: sequenceID,
    track: trackID
)
try project.rippleDeletingRange(
    range,
    in: sequenceID,
    track: trackID
)
try project.splittingClip(clipID, at: razorTime)
try project.slidingClip(clipID, to: newDestination)
try project.slippingClip(clipID, by: delta, within: assetRange)
try project.settingClipSpeed(clipID, to: ClipSpeed(num: 3, den: 2))
try project.settingClipTransform(clipID, transform: ClipTransform(scale: 0.8))
try project.settingClipAnimation(clipID, animation: animation)
try project.settingClipAudio(clipID, audio: audioSettings)
try project.settingClipTransition(clipID, transition: transition)
try project.addingMarker(marker, to: sequenceID)
try project.removingMarker(markerID, from: sequenceID)
```

- Clip lookup for trim and the clip-level tools is global because clip IDs are
  unique across the whole project.
- Every operation returns a new immutable `Project`.
- `insertingClip` and `overwritingClip` accept an optional `id`; otherwise a new
  `ClipID` is generated. Split right-hand parts always get a new UUID.
- `TimelineEditError` reports `clipNotFound(ClipID)`,
  `sequenceNotFound(SequenceID)`, `trackNotFound(TrackID)`, `emptyRange`,
  `invalidSplitPoint(ClipID)`, `sourceRangeOutsideAsset`,
  `markerNotFound(MarkerID)`, `trackLocked(TrackID)`,
  `trackNotEmpty(TrackID)`, `invalidClip(TimelineModelError)`, or
  `arithmeticOverflow`. The wrapped model error keeps the exact invariant that
  failed (`emptySourceRange`, `clipDurationMismatch`, `invalidSpeed`,
  `invalidAnimation`, `invalidAudio`, `invalidTransition`, ...).
- Clips do not move between tracks or sequences in v0.

The clip-level setters in `Project+Motion.swift` replace one aspect of a clip
and revalidate the whole track, so a transition can make a speed change fail.
They never mutate the original project.

## Invariants

1. Clips on a track are sorted by `destRange.start`, never overlap, and never
   have a negative gap. Positive gaps (black/silence) are allowed; a zero gap is
   also allowed.
2. `sourceRange.duration > 0`, and
   `destRange.duration == sourceRange.duration / speed`. `speed` is a positive,
   gcd-normalized fraction. Floating-point duration arithmetic is forbidden.
3. Asset bounds are checked by L2 when the asset is resolved/imported. L1 has
   only `AssetID`, so it cannot and does not validate asset bounds.
4. Sequence IDs are unique within a project, track IDs within a sequence, and
   clip IDs across the entire project. Global clip identity lets an agent
   address any clip with `clip_id` alone.
5. Project and sequence frame rates are strictly positive. A sequence with a
   `nil` frame rate inherits `Project.frameRate`.
6. `schemaVersion` is present and equal to `3` in every serialized project.
7. JSON is the only persistence format for v0; breaking changes require a
   migration script and an ADR. The decoder accepts v1, v2, and v3 and upgrades
   older documents in memory; `ProjectJSON.migrateToCurrent` writes the
   upgraded bytes. An older build does not provide a downgrade path.
8. Splitting a clip always gives the right-hand part a fresh `ClipID`; an
   original ID is never reused for a new part.
9. Marker IDs are unique within a sequence. Markers are metadata and must be
   preserved by every clip edit; only explicit add/remove operations change
   them.
10. Slide never changes `sourceRange`; slip never changes `destRange`. Both
    keep the clip's `ClipID`, asset, duration, speed, animation, and audio
    settings.
11. `Sequence.tracks` is the display order. Earlier video tracks render on top;
    audio tracks mix. Adding a video track inserts at index 0, adding audio
    appends. Removing a track with clips is rejected.
12. A locked track rejects every clip edit with `trackLocked(TrackID)`.
    Locking is per track and does not affect markers.
13. Color, LUT, chroma-key, and mask values are validated by their initializers
    and decoders. A clip holds at most 16 masks, mask IDs are unique on the
    clip, and every `MaskPoint` is finite and inside `0...1`.
14. Masks are straight-line polygons in normalized clip coordinates. Feather is
    a normalized edge width, not a pixel value, so preview and export rasterize
    the same coverage at any resolution.
15. Color and key fields are additive: a clip without them encodes exactly like
    a pre-M6 clip and decodes without a migration.
16. `sourceKind` is additive and defaults to `video`. A `text` clip must carry
    `ClipText`; image/text clips use normal speed only. Still/text durations may
    be extended by mirroring `sourceRange` to `destRange`; there is no asset
    bound to exhaust.
17. A `sequence` clip must carry `nestedSequenceID`, must sit on a video track,
    and may not carry a transition. Its `sourceRange` is non-negative and ends
    within the child sequence's duration. Nesting is acyclic and at most eight
    levels deep.
18. Nested clips keep speed normal and all render fields at their defaults
    (transform, blend, transition, animation, audio, color, LUT, chroma key,
    masks). Unsupported values are rejected with `invalidNestedSequence`.
19. `Sequence.duration` is the maximum `destRange.end` across its tracks; empty
    sequences have zero duration.

## Tool-facing rules (implemented in `packages/EditTools`)

- The authoritative schema is `docs/spec/agent-tools.yaml` (v8, 57 tools including app-local capabilities; 30
  pure in `EditTools` + 13 media in `MediaTools` + 2 host in `AutoEdit`). One call is
  `{ tool, arguments, expected_timeline_version }`; a multi-call transaction
  uses a separate plan envelope with a `plan_id`.
- A successful mutation increments `timeline_version` once. A version mismatch
  returns `version_conflict` and changes nothing. `get_timeline` is read-only
  and never increments.
- A `plan` applies all calls to a working copy; any failure rolls back the whole
  transaction and leaves the version unchanged. A successful plan increments the
  version once.
- The tool set covers insert, overwrite, ripple delete, trim, split, slide, slip,
  marker add/remove, and track add/remove/update. `trim_clip` takes both
  `source_range` and `dest_range`.
- Generated IDs are returned in the result (`clip_ids`, `marker_id`,
  `track_id`) so a plan can refer to them.
- Errors use `invalid_argument`, `not_found`, `version_conflict`,
  `invariant_violation`, or `internal_error`; input is never silently corrected.
- `ToolEngine` is transport-agnostic. MCP/HTTP transport and per-launch auth are
  still open; the engine accepts and returns JSON at the boundary.
- M4–M6 model fields (`speed`, `animation`, `audio`, `transform`,
  `transitionOut`, `color`, `lut`, `chromaKey`, `masks`) are exposed through
  `set_clip_*`, `insert_still_clip`, `insert_text_clip`, and `set_clip_text` in schema v4+. A new tool still requires the spec,
  implementation, tests, and agent-prompt update required by `AGENTS.md` §4.
- Schema v8 adds the optional `Clip.effects` chain (exposed by `set_clip_effects`)
  and additive rich-text fields on `ClipText` (exposed by text tools); schema v7 adds the restricted host tools `terminal` and `web_search`
  executed by AutoEdit (never by the pure engine); schema v6 added the
  read-only media tool `analyze_music_structure`; schema v5 added
  `set_clip_color_curves`, `set_clip_mask_keyframes`, and
  `set_clip_secondary_grade`.
- Nested-sequence placement is not exposed to the tool schema yet (deliberately
  deferred until the L3/L4 agent surface is designed). `get_timeline` still
  returns existing nested clips with their `sourceKind` and
  `nestedSequenceID`.

## Secondary grade

- `Clip.secondaryGrade` is optional and additive. It holds an HSL qualifier
  (`hueCenter` 0...1, `hueWidth` 0...0.5, `softness` 0...0.25, saturation and
  luminance ranges with low <= high, `invert`) and a bounded `ClipColorGrade`.
- Invalid ranges throw `invalidColor`; nested sequence placements require the
  field to stay nil (`invalidNestedSequence`).
- Split/trim/slip/speed/edit copies preserve the field. It is omitted from JSON
  when nil, so pre-existing documents decode unchanged (ADR 0022).

## RGB curves and animated masks

- `ClipColorGrade.curves` is an optional `ClipColorCurves` with `master`, `red`,
  `green`, and `blue` control-point curves. Each is empty (identity) or
  2...16 normalized 0...1 points with strictly increasing x; the mapping is
  piecewise linear, with master applied before the per-channel curve. Identity
  curves normalize to nil and are omitted from JSON.
- `ClipMask.keyframes` adds an optional `[MaskKeyframe]` (`time`, `points`,
  `easing`) with the same vertex count as the mask, strictly increasing clip-local
  times, and `MaskKeyframe.points` interpolating polygons/easing. Mask windowing
  on split/trim and speed time mapping apply to keyframes exactly like transform
  animation; the static `points` remain the seed polygon.
- `Project.rippleDeletingRanges(_:in:)` applies several destination ranges from
  the end across every track of a sequence; any locked track rejects the plan.

## JSON sketch (v3)

`Sequence.frameRate` and `Sequence.markers` are omitted when the sequence
inherits the project default / has no markers. Track fields are omitted at their
defaults (`name == ""`, flags `false`). A nested clip encodes `sourceKind:
"sequence"` and `nestedSequenceID`; its `assetID` is a generated placeholder
that L2 ignores.

```json
{
  "schemaVersion": 3,
  "frameRate": { "num": 30000, "den": 1001 },
  "sequences": [
    {
      "id": "6f1c2d3e-4a5b-4c6d-8e7f-901234567890",
      "name": "Sequence 1",
      "tracks": [
        {
          "id": "1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d",
          "kind": "video",
          "name": "B-roll",
          "isLocked": true,
          "clips": [
            {
              "id": "9f8e7d6c-5b4a-4938-8271-60514f3e2d1c",
              "assetID": "0a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d",
              "sourceRange": {
                "start": { "num": 0, "den": 1 },
                "end": { "num": 5, "den": 1 }
              },
              "destRange": {
                "start": { "num": 0, "den": 1 },
                "end": { "num": 10, "den": 3 }
              },
              "speed": { "num": 3, "den": 2 },
              "audioMode": "muted",
              "transform": { "scale": 0.5, "opacity": 0.8 },
              "blendMode": "screen",
              "transitionOut": {
                "kind": "crossDissolve",
                "duration": { "num": 1, "den": 2 }
              },
              "animation": {
                "tracks": [
                  {
                    "property": "opacity",
                    "keyframes": [
                      {
                        "time": { "num": 0, "den": 1 },
                        "value": 0
                      },
                      {
                        "time": { "num": 10, "den": 3 },
                        "value": 1,
                        "easing": "easeInOut"
                      }
                    ]
                  }
                ]
              },
              "audio": {
                "gain": 0.8,
                "fadeIn": { "num": 1, "den": 2 },
                "fadeOut": { "num": 1, "den": 2 },
                "volumeKeyframes": [
                  {
                    "time": { "num": 0, "den": 1 },
                    "gain": 1
                  },
                  {
                    "time": { "num": 5, "den": 3 },
                    "gain": 0.5
                  }
                ]
              },
              "color": {
                "exposure": 0.2,
                "saturation": 1.1,
                "lift": { "red": 0, "green": 0, "blue": 0.05 },
                "gain": { "red": 1.05, "green": 1, "blue": 0.98 }
              },
              "lut": {
                "path": "/Users/me/LUTs/warm.cube",
                "gridSize": 17,
                "strength": 0.6
              },
              "chromaKey": {
                "keyColor": { "red": 0, "green": 1, "blue": 0 },
                "tolerance": 0.22,
                "softness": 0.12,
                "spill": 0.8
              },
              "masks": [
                {
                  "id": "6b1f0c3e-9a4d-4f62-8e37-1d2c3b4a5f60",
                  "points": [
                    { "x": 0.1, "y": 0.1 },
                    { "x": 0.9, "y": 0.1 },
                    { "x": 0.5, "y": 0.9 }
                  ],
                  "feather": 0.02
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
```

## Out of scope for v0

- Bins and the asset registry.
- Arbitrary effect graphs; M4.1–M6 use one linear grade/key/mask chain.
- Animated color, mask, or text keyframes; M5 only animates `ClipTransform`.
- Combining the HSL qualifier with polygon windows, colour wheels, camera
  matching automation, and mask-path tracking.
- Speed ramps, reverse, freeze frames.
- Audio filters, EQ, compression, and positive dB gain.
- Nested sequences and multicam.
- Linked-track ripple semantics.
- Frame-rate conversion.
- Track reordering UI and per-track blend modes.
- Three/four-point edit state (the underlying insert/overwrite/trim tools
  exist; the source-monitor UI does not).

## Open questions

- Transition handle negotiation is currently "shorten automatically to the
  outgoing handle, hard cut when zero"; a UI may prefer an explicit warning.
- Curves split by razor currently re-ease over the shortened interval. Exact
  cubic subdivision can follow if visible.
- Detached audio clips (声音分离) and link groups are deferred; video clips
  carry their embedded audio for now.
- Whether `FrameRate` should become a distinct type instead of `RationalTime`.
- Where the persistent asset registry lives; v0 keeps it outside L1.
