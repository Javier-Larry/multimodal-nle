# Timeline Core (L1) — v0 spec

Status: v0 in progress. `RationalTime` and `TimeRange` are implemented; the
project model and edit semantics are not.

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

`AssetID`, `SequenceID`, `TrackID`, `ClipID`, `TransitionID`, and `EffectID` are
stable opaque types. Never use an array index as identity. IDs survive edits,
undo, serialization, and agent calls.

## Model (v0)

```text
Project
  schemaVersion: Int (starts at 1)
  sequences: [Sequence]
  bins: [Bin]

Sequence
  id, name
  frameRate: RationalTime
  tracks: [Track]            // video and audio are separate tracks
  transitions: [Transition]

Track
  id, kind (video | audio)
  clips: [Clip]              // ordered by destRange.start

Clip
  id, assetID
  sourceRange: TimeRange     // range inside the asset
  destRange: TimeRange       // range on the sequence timeline
  effects: [Effect]
  keyframes: [Keyframe]

Transition
  id, fromClipID, toClipID
  range: TimeRange
  effect: Effect

Effect
  id, type, parameters
  // v0: ordered linear chain only; arbitrary DAG is out of scope.

Keyframe
  time: RationalTime, value
```

## Edit semantics

Every edit returns a new immutable `Project` (value semantics, CoW). Never
mutate a project in place.

- **insert**: place a clip at a destination time; shift later clips on that
  track to the right by the inserted duration.
- **overwrite**: replace the destination range; split or trim overlapping
  clips as needed. No silent fix-ups.
- **ripple**: remove a destination range and close the gap on that track.
  Linked-track ripple is out of scope for v0.
- **trim**: adjust `sourceRange` and `destRange` together. Extending a clip must
  not overlap its neighbor; reject with an invariant error instead of trimming
  the neighbor implicitly.

Transitions are separate objects. They consume handles from both clips; if the
handles are too short, reject or negotiate an explicit shorter duration. A
transition must never make clips overlap.

## Invariants

1. Clips on a track are sorted by `destRange.start`, never overlap, and never
   have a negative gap. Positive gaps (black/silence) are allowed.
2. `destRange.duration == sourceRange.duration` in v0. Speed effects are out of
   scope.
3. All ranges are inside the asset bounds; `sourceRange.duration > 0`.
4. Every transition references two adjacent clips and has enough handles.
5. `schemaVersion` is present in every serialized project.
6. JSON is the only persistence format for v0; breaking changes require a
   migration script and an ADR.

## Tool-facing rules

- `trim_clip` takes `expected_timeline_version`; a mismatch returns
  `version_conflict` and does not change the timeline.
- The tool layer validates schema and invariants before applying an edit.
- A multi-tool plan carries a `plan_id`; the whole plan is one undo transaction.
- An invalid command returns a structured error; it is never silently corrected.

## JSON sketch (v1)

```json
{
  "schemaVersion": 1,
  "sequences": [
    {
      "id": "seq-1",
      "name": "Sequence 1",
      "frameRate": { "num": 30000, "den": 1001 },
      "tracks": [],
      "transitions": []
    }
  ],
  "bins": []
}
```

## Out of scope for v0

- Multiple video/audio tracks.
- Transitions and arbitrary effect graphs.
- Speed ramps, reverse, freeze frames.
- Nested sequences and multicam.
- Linked-track ripple semantics.
- Frame-rate conversion.

## Open questions

- Transition handle negotiation: reject vs. shorten automatically.
- Whether audio and video clips share a link ID in v1.
- Whether `frameRate` belongs to `Sequence` or `Project`.
