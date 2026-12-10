# Render Pipeline (L2) — spec

Status: M4.1 implemented. `CompositionPlan`, layered playback, embedded video
audio, a custom Metal compositor, transforms/opacity/blend modes, transitions,
H.264/HEVC/ProRes export, platform presets, and `.mnle` project documents work.
Keyframes, speed changes, color, masks, and text are later milestones.

L2 depends only on L1. It owns media resolution, playback, composition,
rendering, export, and the project-document wrapper. It does not know about
Python sidecars or agent tools.

## Composition plan

- `CompositionPlan` is pure data and unit-tested without AVFoundation.
- `videoTracks` keeps one segment list per visible video track, in display order
  (top first). This is what the Metal compositor draws as layers.
- `videoSegments` remains the older topmost-wins flattening for compatibility
  and simple callers; it is not the render path.
- Each `CompositionSegment` carries the clip transform, blend mode, and
  `transitionOut` so the render plan needs no second model lookup.
- `audioTracks` holds one segment list per unmuted audio track.
- `embeddedAudioTracks` holds one segment list per unmuted video track. A video
  clip contributes its asset audio only when `Clip.audioMode == .embedded`.
- Hiding a video track hides only the picture; muting it drops the embedded
  audio. This keeps "hide" and "mute" independent.
- `allAudioTracks` is `audioTracks + embeddedAudioTracks`; preview and export
  both mix every list.

## Playback

- `AVCompositionBuilder` builds one `AVMutableComposition` for preview and
  export. Video uses one composition track per visible timeline video track;
  every audio list becomes its own audio track, mixed by AVFoundation.
- Video orientation is applied by the Metal compositor from each source track's
  `preferredTransform`, not by the composition track.
- The source `AVURLAsset` is kept alive through insertion with
  `withExtendedLifetime`. Tracks do not retain their asset, and a deallocated
  asset makes `insertTimeRange` fail with an opaque `-12780`.
- Audio tracks are created lazily and only after a source with audio is found.
  A silent source must not leave an empty audio track, because
  `AVAssetExportSession` rejects it.
- Missing or short audio is skipped; silence is better than failing the whole
  preview.
- `PlaybackController` owns the `AVPlayer`, drops stale rebuilds with a
  generation counter, and seeks exactly. It attaches the same
  `AVMutableVideoComposition` used by export.

## Metal compositor (M4.1)

- `MetalVideoCompositor` conforms to `AVVideoCompositing` and is set as
  `customVideoCompositorClass` on the video composition. Preview and export
  therefore use the same renderer.
- `RenderPlanBuilder` slices the timeline at every clip and transition
  boundary and emits one `MetalCompositionInstruction` per interval.
- Each instruction lists layers bottom-to-top. Layers carry track ID, transform,
  blend mode, and source orientation. Transitions add a two-source layer.
- `MetalFrameRenderer` renders into a BGRA `CVPixelBuffer` with a runtime-compiled
  Metal library. It supports `normal`, `add`, `multiply`, and `screen` blends.
- `ClipTransform` is applied per clip: aspect-fit, scale, rotation, normalized
  position, and opacity. Positions are fractions of the render frame; positive
  Y is down.
- Transitions use the outgoing clip's handle. The overlay track is placed at the
  cut, the incoming clip fades in, and the duration is shortened to the available
  handle. No handle means a hard cut.
- `crossDissolve`, `wipe`, and `slide` are implemented in one transition shader
  with two textures.

Known limits:

- Transition geometry assumes full-frame clips; per-clip transforms are ignored
  during the transition interval.
- Transition source fitting uses the oriented aspect ratio but does not rotate
  the texture; portrait clips with a 90° preferred transform need a follow-up.
- Transitions are visual only; audio stays a hard cut until audio parameters.
- Keyframes, speed changes, color, masks, and text are not in this renderer yet.

## Export

`SequenceExporter` uses `AVAssetExportSession` over the same composition and
custom compositor as playback. The export preset still chooses the encoder; the
frames come from Metal.

```swift
let result = try await SequenceExporter().export(
    plan: plan,
    assets: [assetID: url],
    settings: settings,
    progress: { value in ... }
)
```

`ExportSettings`:

- `codec`: `h264`, `hevc`, `proRes422`, `proRes4444`.
- `width`/`height`: positive and even.
- `frameRate`: positive `RationalTime`.
- `outputURL`: replaced atomically; an existing file is removed first.

| Codec | Container | Preset |
|---|---|---|
| H.264 | `.mp4` | `AVAssetExportPresetHighestQuality` |
| HEVC | `.mp4` | `AVAssetExportPresetHEVCHighestQuality` |
| ProRes 422 | `.mov` | `AVAssetExportPresetAppleProRes422LPCM` |
| ProRes 4444 | `.mov` | `AVAssetExportPresetAppleProRes4444LPCM` |

`ExportPreset` fixes container and size for common targets:

| Preset | Size | Codec |
|---|---|---|
| `douyinVertical` | 1080×1920 | H.264 |
| `xiaohongshu` | 1080×1440 | H.264 |
| `youtube` | 1920×1080 | H.264 |
| `bilibili` | 1920×1080 | H.264 |
| `wechatChannels` | 1080×1920 | H.264 |
| `proResArchive` | 1920×1080 | ProRes 422 |

Export behavior:

- The output frame rate is exact; frame duration is `1 / frameRate`.
- Sources are aspect-fitted and centered by the Metal layer transform.
  Landscape into portrait gets pillarbox/letterbox bars, not stretching.
- Gaps render black for their full duration.
- When the composition has more than one audio track, the exporter attaches an
  `AVMutableAudioMix` with unity gain. The output then has one mixed audio track
  instead of several parallel tracks that some players would ignore.
- Progress is polled on the main actor; `cancel()` cancels the session and
  removes the partial file.
- A missing asset or an empty video timeline throws before an output file is
  left behind.

Known limits for export:

- Average bitrate is chosen by the AVFoundation preset; arbitrary bitrate and
  two-pass encoding arrive with the writer-based exporter.
- The Metal compositor is required. There is no Core Image or built-in
  compositor fallback.

## Project document (`.mnle`)

`ProjectDocument` wraps the L1 project with media references and metadata. It
is JSON, written atomically, and versioned independently from `Project`.

```json
{
  "formatVersion": 1,
  "modifiedAt": 818590377.578998,
  "project": { "schemaVersion": 2, "frameRate": { "num": 30, "den": 1 }, "sequences": [] },
  "assets": [
    {
      "id": "8de444bf-d83b-4bd0-a3f0-7ac8049a42ee",
      "displayName": "sample.mp4",
      "path": "/Users/me/media/sample.mp4",
      "bookmark": "<base64>",
      "duration": { "num": 8, "den": 1 }
    }
  ]
}
```

- `formatVersion` is 1. Unknown versions are rejected, never guessed.
- `project` is the L1 JSON. An older project document still upgrades v1
  timelines to v2 on load.
- `assets` stores a security-scoped bookmark plus a human-readable path and
  optional duration. Bookmarks are refreshed by the app later; M4.0 only
  resolves them.
- `ProjectDocumentStore.save` creates parent directories and uses
  `Data.write(options: .atomic)`. A failed save leaves the previous file intact.
- `ProjectDocumentStore.load` returns resolved URLs and a `missingAssets` list
  instead of failing the whole project. Relinking UI comes with the UI pass.
- Sandboxed callers must call `startAccessingSecurityScopedResource()` on a
  resolved URL before reading it.

## Headless smoke command

`packages/RenderPipeline` ships a developer executable used to verify the whole
path without UI:

```bash
source tools/env.sh
swift run --package-path packages/RenderPipeline nle-export \
  --input tools/.cache/sample.mp4 \
  --output tools/.cache/m4-demo.mp4 \
  --preset youtube --fps 30
```

It writes the exported file and a sibling `.mnle` document. It is a smoke tool,
not the agent transport.

## Golden tests

- Golden fixtures live under `tests/GoldenFilesTests/`.
- Snapshot updates are manual and must be reviewed by a human.
- Golden tests run on macOS/Apple Silicon only; they are not part of the fast
  unit-test loop.

## Open questions

- FFmpeg subprocess for DNxHD and GOP-level smartcut; not needed for M4.0.
- Arbitrary bitrate/two-pass encoding via `AVAssetWriter`.
- Keyframes, speed changes, and a dedicated `Compositor`/`RenderGraph` protocol.
- Transition source rotation and audio crossfades.
- HDR/EDR policy and color-space conversion.
- Detached audio clips and link groups (声音分离).
