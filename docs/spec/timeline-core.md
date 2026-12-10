# Timeline Core (L1) — v0 spec

Status: v0 in progress, schema v2. `RationalTime`, `TimeRange`, the
`Project`/`Sequence`/`Track`/`Clip`/`Marker` model, trim/insert/overwrite/ripple,
razor split, slide, slip, markers, multi-track ordering, track flags, and undo
are implemented. Effects, keyframes, and the agent tool layer are not.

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
  schemaVersion: Int (must be 2; v1 input is migrated)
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
  sourceRange: TimeRange        // range inside the asset
  destRange: TimeRange          // range on the sequence timeline
  audioMode: embedded | muted   // embedded by default, omitted in JSON
  transform: ClipTransform      // identity by default, omitted in JSON
  blendMode: normal | add | multiply | screen
  transitionOut: Transition?    // at the cut after this clip

ClipTransform
  positionX: Double = 0         // fraction of render width, positive right
  positionY: Double = 0         // fraction of render height, positive down
  scale: Double = 1             // > 0
  rotationDegrees: Double = 0   // clockwise
  opacity: Double = 1           // 0...1

Transition
  kind: crossDissolve | wipe | slide
  duration: RationalTime        // > 0, <= both adjacent source durations

Marker
  id: MarkerID
  time: RationalTime
  name: String
  color: blue | green | orange | red | purple
```

Deferred until the first feature that needs them: `Bin`/asset registry,
`Effect`, `Keyframe`, and `Transition`. L1 stores only `AssetID`; the App/L2
asset resolver owns file URLs, bookmarks, and media metadata.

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

### Render fields

- `transform` is a still transform. Keyframes are a later milestone; v2 only
  stores one value per parameter.
- `blendMode` controls how the layer is composited over the layers below it.
- `transitionOut` sits at the cut after a clip. It requires the next clip on the
  same video track to start exactly at this clip's `destRange.end`, and its
  duration cannot exceed either adjacent source duration. Audio tracks cannot
  carry transitions.
- L1 validates the model. L2 may shorten a transition to the outgoing asset's
  available handle; if there is no handle, the cut stays a hard cut.
- Transitions are visual in v2; audio crossfades arrive with audio parameters.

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
- **trim**: the caller supplies the new `sourceRange` and `destRange`; both
  durations must match. The clip keeps its ID, asset, sequence, and track. If
  the new destination overlaps a neighbor, reject instead of trimming the
  neighbor implicitly. v0 does not choose a trim anchor; the caller decides
  where the clip sits on the timeline. Trim does not split a clip.
- **razor/split**: split one clip at a point strictly inside its destination
  range. The left part keeps the original `ClipID`; the right part always gets
  a fresh ID. Source and destination ranges split at the same offset. Points on
  a boundary or outside the clip are rejected.
- **slide**: move a clip along the timeline by rewriting only `destRange`; the
  source window and duration stay unchanged. A slide that would overlap a
  neighbor is rejected; v0 never pushes neighbors.
- **slip**: shift the source window inside a clip while `destRange` stays put.
  The source window must stay at or after zero; when the caller supplies the
  asset duration, it must also stay inside the asset. L1 stores no asset
  metadata, so the caller passes that bound explicitly.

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
  failed (`emptySourceRange`, `clipDurationMismatch`, `overlappingClips`, ...).
- Clips do not move between tracks or sequences in v0.

Transitions are deferred to v1. When they arrive they consume handles from both
clips; if the handles are too short, reject or negotiate an explicit shorter
duration. A transition must never make clips overlap.

## Invariants

1. Clips on a track are sorted by `destRange.start`, never overlap, and never
   have a negative gap. Positive gaps (black/silence) are allowed; a zero gap is
   also allowed.
2. `destRange.duration == sourceRange.duration` in v0, and
   `sourceRange.duration > 0`. Speed effects are out of scope.
3. Asset bounds are checked by L2 when the asset is resolved/imported. L1 has
   only `AssetID`, so it cannot and does not validate asset bounds.
4. Sequence IDs are unique within a project, track IDs within a sequence, and
   clip IDs across the entire project. Global clip identity lets an agent
   address any clip with `clip_id` alone.
5. Project and sequence frame rates are strictly positive. A sequence with a
   `nil` frame rate inherits `Project.frameRate`.
6. `schemaVersion` is present and equal to `2` in every serialized project.
7. JSON is the only persistence format for v0; breaking changes require a
   migration script and an ADR. The decoder accepts v1 and upgrades it to v2 in
   memory; `ProjectJSON.migrateToCurrent` writes the upgraded bytes. A v2 build
   does not provide a downgrade path.
8. Splitting a clip always gives the right-hand part a fresh `ClipID`; an
   original ID is never reused for a new part.
9. Marker IDs are unique within a sequence. Markers are metadata and must be
   preserved by every clip edit; only explicit add/remove operations change
   them.
10. Slide never changes `sourceRange`; slip never changes `destRange`. Both
    keep the clip's `ClipID`, asset, and duration.
11. `Sequence.tracks` is the display order. Earlier video tracks render on top;
    audio tracks mix. Adding a video track inserts at index 0, adding audio
    appends. Removing a track with clips is rejected.
12. A locked track rejects every clip edit with `trackLocked(TrackID)`.
    Locking is per track and does not affect markers.

## Tool-facing rules (implemented in `packages/EditTools`)

- The authoritative schema is `docs/spec/agent-tools.yaml` (v2). One call is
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

## JSON sketch (v2)

`Sequence.frameRate` and `Sequence.markers` are omitted when the sequence
inherits the project default / has no markers. Track fields are omitted at their
defaults (`name == ""`, flags `false`).

```json
{
  "schemaVersion": 2,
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
                "end": { "num": 5, "den": 1 }
              },
              "audioMode": "muted",
              "transform": { "scale": 0.5, "opacity": 0.8 },
              "blendMode": "screen",
              "transitionOut": {
                "kind": "crossDissolve",
                "duration": { "num": 1, "den": 2 }
              }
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
- Effects and keyframes.
- Speed ramps, reverse, freeze frames.
- Nested sequences and multicam.
- Linked-track ripple semantics.
- Frame-rate conversion.
- Track reordering UI and per-track blend modes.
- Three/four-point edit state (the underlying insert/overwrite/trim tools
  exist; the source-monitor UI does not).

## Open questions

- Transition handle negotiation (v1): reject vs. shorten automatically.
- Detached audio clips (声音分离) and link groups are deferred; video clips
  carry their embedded audio for now.
- Whether `FrameRate` should become a distinct type instead of `RationalTime`.
- Where the persistent asset registry lives; v0 keeps it outside L1.
