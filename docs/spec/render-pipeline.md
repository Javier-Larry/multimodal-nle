# Render Pipeline (L2) — spec

Status: M6 implemented. `CompositionPlan`, layered playback, embedded video
audio, a custom Metal compositor, transforms/opacity/blend modes, transitions,
constant speed, transform keyframes, audio gain/fades/volume automation, color
grading, `.cube` LUTs, chroma key, polygon masks, H.264/HEVC/ProRes export,
platform presets, `.mnle` project documents, and a headless scope analyzer work.
Text, secondary grading, and speed ramps are later milestones. The 3D text
renderer (`Text3DSpec` → `Text3DSceneBuilder` → `Text3DRenderer`) writes
transparent ProRes 4444 `.mov` assets via SceneKit/Metal without changing the
timeline model.

L2 depends only on L1. It owns media resolution, playback, composition,
rendering, export, and the project-document wrapper. It does not know about
Python sidecars or agent tools.

## Composition plan

- `CompositionPlan` is pure data and unit-tested without AVFoundation.
- `videoTracks` keeps one segment list per visible video track, in display order
  (top first). This is what the Metal compositor draws as layers.
- `videoSegments` remains the older topmost-wins flattening for compatibility
  and simple callers; it is not the render path.
- Each `CompositionSegment` carries the clip transform, blend mode,
  `transitionOut`, speed, animation, audio, color grade, LUT reference, chroma
  key, and masks so the render plan needs no second model lookup.
- `sourceRange` is mapped from destination time through `speed` when a lower
  layer's cut fragments an upper clip; contiguous slices merge back into one
  segment only when all render fields match.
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
- Speed is applied with `scaleTimeRange` immediately after each insertion.
  Applying it later would shift every following segment. Audio is scaled the
  same way; speed-changed audio uses the `.spectral` time-pitch algorithm.
- Audio gain, fades, and volume keyframes become `AVAudioMixInputParameters`
  ramps. Eased keyframes are subdivided into 16 linear ramps, because
  `AVAudioMix` only interpolates linearly. A unity clip resets its input to 1 at
  its start so a previous ramp cannot leak across a cut.
- `PlaybackController` owns the `AVPlayer`, drops stale rebuilds with a
  generation counter, and seeks exactly. It attaches the same
  `AVMutableVideoComposition` and `AVAudioMix` used by export.

## Metal compositor (M4.1)

- `MetalVideoCompositor` conforms to `AVVideoCompositing` and is set as
  `customVideoCompositorClass` on the video composition. Preview and export
  therefore use the same renderer.
- `RenderPlanBuilder` slices the timeline at every clip and transition
  boundary and emits one `MetalCompositionInstruction` per interval.
- Each instruction lists layers bottom-to-top. Layers carry track ID, transform,
  blend mode, source orientation, optional animation, and the clip's timeline
  start. Transitions add a two-source layer.
- An animated layer evaluates its transform at
  `request.compositionTime - clipStart` for every frame. The instruction sets
  `containsTweening` when any layer is animated, which keeps AVFoundation from
  reusing static frames.
- Speed needs no shader work: the composition track already contains
  time-scaled source frames, so the compositor sees destination-time frames.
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

## Color, LUT, chroma key, and masks (M6)

- There is exactly one effect path: grade → LUT → chroma key → mask alpha, all
  inside the same fragment shader. No Core Image fallback exists, so preview
  and export cannot drift.
- The grade is exposure in stops, contrast, saturation, temperature, and tint.
  It mirrors `ClipColorGrade` and runs before the LUT.
- `LUTLoader` parses `.cube` files itself. It caps the file at 8 MB, requires
  `LUT_3D_SIZE` to match `ClipLUT.gridSize` (2…64), and accepts only the 0…1
  domain. Entries copy straight into a 3D texture in red-fastest order, which is
  both the `.cube` and Metal layout.
- LUTs load once per build into `CompositionBuild.luts`; the renderer caches the
  `MTLTexture` by `LUTTable.id` and drops the cache after 32 entries. Per-clip
  strength blends between the graded and LUT-mapped color.
- Chroma key converts the key color and each pixel to BT.709 Cb/Cr, so shadows
  and highlights on a green screen key the same. `tolerance` is the fully
  transparent radius, `softness` widens the edge, and `spill` pulls the key hue
  toward the red/blue floor on partially transparent pixels.
- Masks are rasterized on the CPU once per build (`MaskRasterizer`) into a
  512² single-channel `MaskCoverage`. Multiple masks multiply, each mask can be
  inverted, and feather is measured in normalized coordinates so resolution
  does not change the shape. The renderer uploads coverage as `r8Unorm` and
  caches it by coverage ID.
- Masks sample in source UV space, so they follow the clip's transform and stay
  aligned with the picture. Transitions apply each side's key and mask with its
  own uniforms and coverage texture.
- `ScopeAnalyzer` is headless: it produces a per-column luma waveform and a
  Cb/Cr vectorscope from a BGRA `CVPixelBuffer`, plus min/max/mean luma and a
  clipping helper.
- `FrameSampler` renders one BGRA frame at a requested time through the same
  composition and Metal compositor.
- Image clips are loaded once per build as `CGImage` (alpha preserved). Text
  clips are rasterized with CoreText at the render size. Both become ordinary
  Metal layers, so transform keyframes, color, LUT, key, and masks apply.
- AVFoundation needs a video track with real frames. L2 generates a cached
  one-second black 320×180 H.264 asset and inserts it as a base track covering
  the timeline; compositor instructions always require it. Stills-only projects
  therefore preview and export without generating per-image videos. The color page feeds that frame to
  `ScopeAnalyzer`, so scopes show graded/keyed pixels rather than raw source.

Known limits:

- Transition geometry assumes full-frame clips; per-clip transforms are ignored
  during the transition interval.
- Transition source fitting uses the oriented aspect ratio but does not rotate
  the texture; portrait clips with a 90° preferred transform need a follow-up.
- Transitions are visual only; audio stays a hard cut.
- A keyframe curve split by a razor is re-eased over the shortened interval;
  exact cubic subdivision is not implemented.
- Masks are single straight-line polygons; bezier handles, animated paths, and
  boolean mask modes are future additive work. Secondary grading (qualifiers,
  shaped windows) and text are not in this renderer yet.
- `FrameSampler` is for stills/scopes; it builds a composition per call and is
  not a playback path.
- Chroma key has no garbage matte or edge-shrink control; use a mask for that.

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
- The exporter attaches an `AVMutableAudioMix` when there is more than one audio
  track or any clip has non-unity gain/fades/automation. The output then has one
  mixed audio track instead of several parallel tracks that some players would
  ignore. A single untouched audio track needs no mix.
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
# Wrap one input file in a new project.
swift run --package-path packages/RenderPipeline nle-export \
  --input tools/.cache/sample.mp4 \
  --output tools/.cache/m4-demo.mp4 \
  --preset youtube --fps 30

# Replay a saved project, including speed, keyframes, and audio shaping.
swift run --package-path packages/RenderPipeline nle-export \
  --project tools/.cache/m5-demo.mnle \
  --output tools/.cache/m5-demo.mp4 \
  --preset youtube --fps 30

# M6: green-screen foreground over a graded, LUT-mapped background, plus a
# masked accent layer. The document points at local demo media in tools/.cache.
swift run --package-path packages/RenderPipeline nle-export \
  --project tools/.cache/m6-demo.mnle \
  --output tools/.cache/m6-demo.mp4 \
  --preset youtube --fps 30
```

The input mode writes the exported file and a sibling `.mnle` document. The
project mode resolves the document's assets and renders through the same
composition path as the app. It is a smoke tool, not the agent transport.

## Motion and text tracking

- `MotionTracker.track(assetURL:sourceRange:target:options:)` samples frames at
  a fixed source interval (capped by `maxSamples`) and tracks either the largest
  face (`VNDetectFaceRectanglesRequest` + `VNTrackObjectRequest` through
  `VNSequenceRequestHandler`) or a normalized top-left `TrackingTarget.rect`.
  Lost frames carry the last geometry with `isLost = true`.
- `TextTracker.animation(samples:timing:baseTransform:existing:options:)` is a
  pure keyframe builder: source time maps to local destination time via
  `destinationOffset + (t - sourceStart) / speed`, smoothing is a centered
  moving average, lost gaps hold the last value, keyframes are quantized to
  1/600 s, clamped to the clip duration, value-error simplified, and merged
  with existing non-position tracks. Output is ordinary `ClipAnimation`.
- `TextTrackingTargetResolver` picks the overlapping video clip with the
  largest destination overlap from timeline data alone. The App uses it for
  "文字追踪" on a selected text clip.

## Loudness meter (EBU R128)

- `LoudnessAnalyzer.analyze(samples:sampleRate:)` and `.analyze(url:)` implement
  ITU-R BS.1770 K-weighting, 400 ms blocks at 75% overlap, absolute -70 LUFS and
  relative -10 LU gates, 3 s short-term loudness with EBU Tech 3342 LRA,
  sample peak, and 4x windowed-sinc true peak. 5.1 channel weights follow
  BS.1770 (LFE excluded).
- Results are measurement only (`LoudnessReport`); the app shows integrated
  loudness, true peak, sample peak, and LRA in the audio page. Positive gain
  still needs a real DSP stage.
- CLI: `swift run --package-path packages/RenderPipeline nle-loudness
  --input <file> [--target -14]`.

## Secondary grade

- `Clip.secondaryGrade` reaches the existing fragment and transition shaders as
  7 extra `float4` fields on `ColorUniforms` (`secondaryLift/Gamma/Gain`,
  `qualifierA/B`, `secondaryParams/Params2`).
- The qualifier converts pre-grade RGB to HSL and builds a feathered mask from
  the hue band (circular), saturation range, and luminance range; `invert`
  flips it. The secondary grade runs `graded_params` and mixes by that mask.
  No extra pass or texture is used.

## RGB curves, animated masks, and audio additions

- RGB curves are baked into a 256x1 `rgba32Float` lookup texture per curve set
  and sampled in the existing grade shader after the secondary grade; master is
  applied before per-channel curves, piecewise linearly.
- Animated masks add `destRange.start + keyframe.time` to render-plan
  boundaries; `MaskRasterizer.coverage(masks:at:duration:)` evaluates the
  interpolated polygon at each instruction start. Static masks keep the old
  fast path and texture cache keyed by coverage ID.
- Audio transitions emit equal-power crossfades in `AVAudioMix` ramps:
  outgoing clips fade with `cos(progress*pi/2)` over the last transition
  duration, incoming adjacent clips fade with `sin(progress*pi/2)` over the
  same duration.
- `PlaybackController.audioMeter` attaches an `MTAudioProcessingTap` to the
  player item's audio mix and exposes `AudioLevels` (linear peaks + 0...1
  display scale with -60 dB floor); the transport bar draws two live bars.
- `SequenceExporter.export` measures the written file with
  `LoudnessAnalyzer.analyze(url:)` and stores `ExportResult.loudness`; the
  deliver page shows integrated LUFS and true peak in the job message.
- `LoudnessAnalyzer.analyze(plan:assets:)` measures the mixed timeline without
  writing a movie; `LoudnessReport.attenuationGain(toTarget:)` returns a linear
  gain <= 1 or nil when boosting is required.

## 3D text rendering

- `Text3DSpec` is pure data plus validation (no SceneKit/AppKit imports); see
  `docs/spec/media-tools.md` for bounds. `Text3DColor` parses `#RRGGBB` and
  `#RRGGBBAA`.
- `Text3DSceneBuilder` (`@MainActor`) resolves PingFang SC Semibold by default
  or rejects a missing explicit font, builds one `SCNText` per line with the
  requested extrusion depth and chamfer radius, centers lines with vertical
  spacing, applies one PBR material preset, adds a gradient lighting
  environment and ambient/directional key-fill-rim lights, frames the content
  for the output aspect ratio, and poses the camera from frame progress with an
  absolute look-at transform. Transparent background uses an alpha-0 clear
  color; solid background also sets `scene.background`.
- `Text3DRenderer` (`@MainActor`) renders each frame with `SCNRenderer.render`
  at SceneKit time 0 into a Metal-backed BGRA pixel buffer and appends it to an
  `AVAssetWriter` ProRes 4444 `.mov` (`kCVReturnSuccess`, 600 timescale).
  Random-access frame draws return the same camera pose; GPU rasterization may
  differ by a couple of 8-bit levels at edges. Alpha survives the round trip
  (opaque pixels decode at 254/255), and transparent titles composite over
  lower video tracks with the existing Metal compositor.
- `packages/RenderPipeline/Tests/RenderPipelineTests/Text3DTests.swift` covers
  spec validation, scene construction, deterministic/animated transparent
  frames, solid backgrounds, and ProRes 4444 codec/size/duration/alpha.

## Golden tests

- Golden fixtures live under `tests/GoldenFilesTests/`.
- Snapshot updates are manual and must be reviewed by a human.
- Golden tests run on macOS/Apple Silicon only; they are not part of the fast
  unit-test loop.

## Open questions

- FFmpeg subprocess for DNxHD and GOP-level smartcut; not needed for M4.0.
- Arbitrary bitrate/two-pass encoding via `AVAssetWriter`.
- A dedicated `Compositor`/`RenderGraph` protocol; M6 still drives
  `AVMutableVideoComposition` directly.
- Transition source rotation, transition-time clip transforms, and audio
  crossfades.
- Speed ramps, reverse, and freeze frames.
- Secondary qualifier combined with polygon windows, colour wheels, and
  animated masks/bezier mask handles.
- HDR/EDR policy and color-space conversion.
- Detached audio clips and link groups (声音分离).
