# Render Pipeline (L2) — v0 spec

Status: v0 playback path implemented. `CompositionPlan` is pure and tested;
`AVCompositionBuilder` + `PlaybackController` use AVFoundation. The `Compositor`
protocol, export, and bookmark resolution are not implemented yet.

L2 depends only on L1. It owns media resolution, playback, composition, and
export. It does not know about Python sidecars or agent tools.

## v0 scope

- Resolve `AssetID` to a local file URL/security-scoped bookmark.
- Read source frame rate, duration, color space, and audio layout.
- Play a single video track + single audio track.
- Export the same sequence with frame-accurate cuts.
- Golden-file snapshot test for one short fixture.

No Metal filters, HDR/EDR grading, smartcut, transitions, or multi-track mixing
in v0.

## Compositor boundary

Define the protocol before choosing an implementation:

```swift
public protocol Compositor: Sendable {
    func render(
        at time: RationalTime,
        sequence: Sequence,
        assets: AssetResolver
    ) async throws -> CVPixelBuffer
}
```

- `AssetResolver` maps `AssetID` to a URL/bookmark and cached media metadata.
- The MVP backend may build an `AVMutableVideoComposition`, but timeline/edit
  logic must not live inside the composition builder.
- A Metal backend is a later implementation of the same protocol. Do not write
  code that only works with `AVMutableVideoComposition`.

## Playback (implemented path)

- `CompositionPlan.make(videoTrack:)` maps each clip to a
  `CompositionSegment` with asset, source range, and destination range. It
  contains no AVFoundation code and is unit-tested, including gaps.
- `AVCompositionBuilder` resolves asset URLs, loads tracks, and inserts video
  and audio into an `AVMutableComposition`. Empty destination gaps stay empty.
- `PlaybackController` owns the `AVPlayer`, drops stale rebuilds with a
  generation counter, and seeks exactly to a requested time.
- The timeline remains the source of truth; every edit rebuilds the player
  item from the current `Project`.
- Audio is pulled from each clip's asset. A video-only asset plays silent
  instead of failing the preview.

## Playback and export

- Playback uses AVFoundation; the timeline remains the source of truth.
- Export uses `AVAssetWriter`/`AVAssetReader` or `AVAssetExportSession` for the
  MVP. Frame-accurate cuts near non-keyframes require re-encoding.
- GOP-level smartcut is not an AVFoundation feature. Do not promise it without
  an ADR and a concrete FFmpeg (or custom bitstream) plan.

## Asset resolution

- L1 stores only `assetID`; no file bytes or URLs in the timeline model.
- L2 resolves assets through `AssetResolver`; sandboxed builds must use
  security-scoped bookmarks.
- Missing/offline assets are explicit errors, not silent black frames.

## Golden tests

- Golden fixtures live under `tests/GoldenFilesTests/`.
- Snapshot updates are manual and must be reviewed by a human.
- Golden tests run on macOS/Apple Silicon only; they are not part of the fast
  unit-test loop.

## Open questions

- Whether export uses AVFoundation only or adds FFmpeg.
- Minimum macOS version and HDR/EDR policy.
- How audio and video tracks are mixed and monitored.
