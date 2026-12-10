# ADR 0009 — M4.0 export, embedded audio, and project documents

Status: accepted
Date: 2026-12-10

## Context

M3 finished the AI tool engine, but the app still could not produce a file:
there was no export, no save/open, and importing a video silently dropped its
audio because playback only mixed clips placed on audio tracks. The original M4
bundled the Metal compositor, export, and output settings into one block with no
visible result for one to two weeks. The user asked for output first and for the
UI/agent layers to come last.

## Decision

### Embedded audio

- Add `Clip.audioMode` (`embedded` by default, `muted` optional). The field is
  additive in JSON v2: it is omitted at the default and old clips decode as
  `embedded`, so no migration is needed.
- `CompositionPlan.embeddedAudioTracks` holds the audio of video clips, one
  segment list per unmuted video track. A video track's `isMuted` drops that
  audio; `isHidden` only hides the picture.
- No link IDs and no detached-audio clips yet. Moving, trimming, splitting, or
  slipping a video clip moves its embedded audio automatically.
- Track name, mute, hide, and lock flags must survive every clip edit. This
  fixes a pre-existing bug where rebuilding a track reset all four.

### Export fast path

- Implement export now with `AVAssetExportSession` over the same
  `AVMutableComposition` used by preview. It handles multi-track video, gaps,
  and embedded audio without waiting for Metal.
- `ExportSettings` fixes codec, even dimensions, frame rate, and output URL.
- `ExportPreset` covers 抖音、小红书、YouTube、B站、视频号 and a ProRes archive
  preset. H.264/HEVC write `.mp4`; ProRes writes `.mov`.
- Sources are aspect-fitted and centered per segment; gaps render black.
- Audio composition tracks are created lazily. A silent source must not leave an
  empty audio track, because AVFoundation rejects it during export.
- The source `AVURLAsset` stays alive through track insertion; tracks do not
  retain their asset and a deallocated asset fails with `-12780`.
- Arbitrary bitrate, effects, transitions, and the Metal compositor are
  explicitly deferred to M4.1.

### Project document

- Add `ProjectDocument` / `ProjectDocumentStore` in L2 and a `.mnle` JSON file
  with `formatVersion: 1`.
- The wrapper stores the L1 `Project` plus asset references: ID, display name,
  path, security-scoped bookmark, and optional duration.
- Saves are atomic. Loads return resolved URLs plus a `missingAssets` list
  instead of failing the whole project. Relinking UI comes with the UI pass.
- Unknown document versions are rejected, not guessed. A v1 timeline inside a
  document still upgrades to v2 through the existing L1 decoder.

### Scope ordering

- UI and agent wiring stay last. The only executable added now is a developer
  smoke command (`nle-export`) that exercises the same library APIs.

## Consequences

- Importing a video keeps its sound, and exporting a silent video no longer
  fails on an empty audio track.
- The first end-to-end artifact exists: a real 1920×1080 MP4 plus a reopenable
  `.mnle` document.
- Export quality is preset-driven until the writer-based exporter lands.
- The render spec now distinguishes `audioTracks` from `embeddedAudioTracks`;
  callers that mix audio must use `allAudioTracks`.
- M4.1 can replace the video-composition instructions with the Metal compositor
  without changing `ExportSettings`, `ProjectDocument`, or callers.
