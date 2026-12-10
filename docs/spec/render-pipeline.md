# Render Pipeline (L2) — spec

Status: M4.0 implemented. `CompositionPlan`, multi-track playback, embedded
video audio, H.264/HEVC/ProRes export, platform presets, and `.mnle` project
documents work. The Metal `Compositor` is M4.1 and not implemented yet.

L2 depends only on L1. It owns media resolution, playback, composition, export,
and the project-document wrapper. It does not know about Python sidecars or
agent tools.

## Composition plan

- `CompositionPlan` is pure data and unit-tested without AVFoundation.
- Video is flattened to one topmost-wins segment list: the first visible video
  track covering an interval contributes it. Gaps stay gaps.
- `audioTracks` holds one segment list per unmuted audio track.
- `embeddedAudioTracks` holds one segment list per unmuted video track. A video
  clip contributes its asset audio only when `Clip.audioMode == .embedded`.
- Hiding a video track hides only the picture; muting it drops the embedded
  audio. This keeps "hide" and "mute" independent.
- `allAudioTracks` is `audioTracks + embeddedAudioTracks`; preview and export
  both mix every list.

## Playback

- `AVCompositionBuilder` builds one `AVMutableComposition` for preview and
  export. Video uses one composition track; every audio list becomes its own
  audio track, mixed by AVFoundation.
- The source `AVURLAsset` is kept alive through insertion with
  `withExtendedLifetime`. Tracks do not retain their asset, and a deallocated
  asset makes `insertTimeRange` fail with an opaque `-12780`.
- Audio tracks are created lazily and only after a source with audio is found.
  A silent source must not leave an empty audio track, because
  `AVAssetExportSession` rejects it.
- Missing or short audio is skipped; silence is better than failing the whole
  preview.
- `PlaybackController` owns the `AVPlayer`, drops stale rebuilds with a
  generation counter, and seeks exactly.

## Export (M4.0 fast path)

`SequenceExporter` uses `AVAssetExportSession` over the same composition as
playback. This is deliberately not the final renderer: it carries multiple
tracks, gaps, and embedded audio, but no effects, transitions, keyframes, or
custom Metal composition.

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
- Sources are aspect-fitted and centered with a per-segment transform.
  Landscape into portrait gets pillarbox/letterbox bars, not stretching.
- Gaps render black for their full duration.
- When the composition has more than one audio track, the exporter attaches an
  `AVMutableAudioMix` with unity gain. The output then has one mixed audio track
  instead of several parallel tracks that some players would ignore.
- Progress is polled on the main actor; `cancel()` cancels the session and
  removes the partial file.
- A missing asset or an empty video timeline throws before an output file is
  left behind.

Known limits for M4.0:

- Average bitrate is chosen by the AVFoundation preset; arbitrary bitrate and
  two-pass encoding arrive with the writer-based exporter.
- Mixed source resolutions use per-segment fit transforms on one composition
  track. The Metal compositor will replace this with a real render graph.
- No transitions, color, masks, keyframes, or per-track blend modes yet.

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
- Metal compositor and the final `Compositor` protocol implementation (M4.1).
- HDR/EDR policy and color-space conversion.
- Detached audio clips and link groups (声音分离).
