# ADR 0015 — Still image and editable text layers

Status: accepted
Date: 2026-12-12

## Context

Photos, stickers, and text were missing. Generating a video file for every
still would make files large, cap the clip duration, and lose PNG alpha. Text
also has to stay editable after insertion.

## Decision

- L1 adds an additive `Clip.sourceKind` (`video` / `image` / `text`, default
  `video`) and an optional `Clip.text`.
- `ClipText` stores content, optional font name, normalized font size, color,
  alignment, stroke width/color, and optional background. All values are
  validated and JSON-stable.
- Image and text clips keep the existing duration invariant by mirroring
  `sourceRange` to the destination duration. The UI may extend them to any
  length (still clips are not bounded by an asset duration).
- L2 loads image files once per build (`CGImage`, alpha preserved) and
  rasterizes text with CoreText at the render size. Both become normal Metal
  layers, so transform keyframes, color, LUT, chroma key, and masks apply
  unchanged.
- AVFoundation still needs a video track with frames. L2 generates a cached
  one-second black 320×180 H.264 asset and inserts it as a base track under the
  whole timeline. Instructions always require that track, so custom-compositor
  intervals are invoked even when the visible content is only stills/text.
- Preview and export share this path.
- Stickers are image files: a built-in Twemoji subset (CC-BY 4.0, bundled) plus
  user-imported PNGs. Both create 3-second image clips that can be extended.

## Explicit limits

- Transitions between still/text/video clips are supported by rendering each
  side through the existing transition shader (images are sampled as textures).
  Per-clip transforms are still ignored during the transition interval, matching
  the existing video transition limitation.
- Text supports basic typography (font, size, color, alignment, stroke,
  background) but no title templates or per-character animation. Transform
  keyframes still animate the whole text layer.
- Still/text clips accept the same constant speed field as video; speed ramps
  and reverse remain video features.
- The black base track is an implementation detail and never appears as a
  user-visible track.

## Consequences

- PNG alpha survives preview and export; photos and stickers can be layered
  over video.
- Image and text clips can be trimmed to any duration without re-encoding.
- Project JSON only stores paths/styles, not rendered pixels.
- Adding text effects and title templates builds on `ClipText` instead of a
  separate generator subsystem.
