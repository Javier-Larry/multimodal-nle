# ADR 0021 — Lift/gamma/gain, shot matching, and timeline integration

Status: accepted
Date: 2026-12-13

## Context

M6 shipped a single primary grade (`exposure`, `contrast`, `saturation`,
`temperature`, `tint`). Users asked for secondary-style channel control and a
one-click way to match a cut to its neighbor. Separately, AI candidates could
only be applied as a new sequence, and export/relink/template state was lost on
restart.

## Decision

- Extend `ClipColorGrade` with three optional `ColorGradeRGB` triplets:
  `lift` (neutral 0, -1...1 per channel), `gamma` (neutral 1, 0.2...4), and
  `gain` (neutral 1, 0...4). Neutral values are omitted from JSON, so old clips
  and documents decode unchanged. This is additive, not a schema-version bump.
- Apply them in the existing grade shader after temperature/tint:
  `c += lift; c = pow(c, 1/gamma); c *= gain`, before LUT and clamping.
  `ColorUniforms` grows three `float4` fields to keep 16-byte alignment.
- Shot matching is a deterministic, bounded grade: exposure from the luma
  ratio, per-channel gain from normalized color balance, clamped to ±1.5 stops
  and 1/1.5...1.5. It is not a learned color-transfer model and remains fully
  editable.
- AI candidates gain "append to current timeline": generated tracks are offset
  to the current sequence duration, clip IDs are regenerated, video tracks go
  on top, audio tracks at the end, and the whole merge is one undo step.
- Rendering, autosave, template presets, and media relinking stay in the app
  layer; none of them changes L1 clip semantics.

## Consequences

- Old documents remain valid; new fields add at most three small JSON objects.
- `set_clip_color` accepts `lift`/`gamma`/`gain` objects and validates them with
  the same `invalid_argument` path.
- Shot matching can over-correct when a shot is nearly black; it returns the
  base grade for a black source instead of producing extreme gains.
- The append path does not rewrite existing clips, so A/B comparisons are safe
  and undoable. It does not yet merge into the same track when the playhead is
  inside existing content.
