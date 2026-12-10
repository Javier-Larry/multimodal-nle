# ADR 0012 — Color grading, LUTs, chroma key, and polygon masks

Status: accepted
Date: 2026-12-10

## Context

M4.1 established one Metal compositor for preview and export, and M5 added
per-clip transform animation, speed, and audio shaping. M6 adds the four
picture operations an editor reaches for next:

1. a basic color grade,
2. `.cube` LUT import,
3. green/blue-screen keying,
4. mask-based alpha shaping,
5. scope readouts for judging the result.

The constraints are the same as M4.1: no second render path, no schema
migration, deterministic preview/export parity, and no per-frame file I/O.

## Decision

### Model

- Add `Clip.color: ClipColorGrade` with exposure (stops), contrast, saturation,
  temperature, and tint. Identity is the default and is omitted from JSON.
- Add `Clip.lut: ClipLUT?` as `{ path, gridSize, strength }`. L1 stores a path
  and a grid size, not pixel data: it must not read files. The path is
  user-controlled data and is bounded (non-empty, ≤4096 characters, no NUL).
- Add `Clip.chromaKey: ClipChromaKey?` with an RGB key color, tolerance,
  softness, and spill strength, all validated to `0...1`.
- Add `Clip.masks: [ClipMask]`, each a closed straight-line polygon of 3…256
  normalized points with feather and inversion. A clip holds at most 16 masks
  and mask IDs are unique on the clip.
- All fields are additive and omitted at defaults. Schema stays v2; existing
  documents decode unchanged.
- Add `MaskID` as a stable opaque identity, not an array index.

### Rendering

- Extend the existing fragment shader with one linear chain:
  grade → LUT → chroma key → mask alpha. There is no Core Image fallback; a
  second implementation would inevitably drift from the export.
- Chroma key works in the Cb/Cr plane so brightness changes do not move the
  matte. `tolerance` is the fully transparent radius, `softness` adds a linear
  ramp, and `spill` desaturates the key hue toward the pixel's other channels on
  partially transparent edges.
- `LUTLoader` is self-written: it caps files at 8 MB, requires `LUT_3D_SIZE` to
  match the clip's grid size (2…64), rejects non-0…1 domains, and copies entries
  into red-fastest 3D-texture order. LUTs load once per composition build.
- Masks rasterize on the CPU once per build into a 512² coverage map
  (`MaskRasterizer`). Coverage is normalized, so preview and export at different
  sizes sample the same shape; multiple masks multiply (intersection) and each
  can be inverted. The GPU only samples one `r8Unorm` texture per layer.
- Masks sample in source UV space: they follow the clip's transform instead of
  being fixed to the render frame.
- Transitions evaluate key and mask per side, using each clip's own uniforms and
  coverage texture.
- `ScopeAnalyzer` is a headless API returning a per-column luma waveform, a
  Cb/Cr vectorscope, and luma statistics from a BGRA pixel buffer. Drawing the
  scopes is deferred to the UI pass; grading logic and the agent can already
  read the numbers.

### Explicit limits

- Masks are single polygons without bezier handles or animated paths. Those are
  additive later; the renderer already multiplies coverage maps.
- Secondary grading (qualifiers, shaped windows) is not implemented; a mask plus
  a grade on a duplicate layer is the workaround until then.
- Chroma key has no garbage matte, edge shrink, or light wrap; a mask handles
  garbage-matting needs.
- Scopes are computed on the CPU for one frame. A live Metal compute path can
  replace the sampling later without changing the report shape.
- HDR/EDR color management is unchanged: AVFoundation still owns the source
  color space, and the shader works in the sampled 0…1 space.

## Consequences

- Preview, export, and the headless replay tool share one color/key/mask path.
- JSON stays compact: a clip with no grade, LUT, key, or mask is byte-identical
  to its pre-M6 form.
- Mask rasterization is deterministic and testable without a GPU; shader tests
  use synthetic BGRA buffers and real exports.
- The AI tool surface still needs `set_clip_color`, `set_clip_lut`,
  `set_clip_chroma_key`, and `set_clip_masks` entries plus schema, tests, and a
  prompt update before agents can invoke M6 features.
