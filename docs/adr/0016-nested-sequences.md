# ADR 0016 — Nested sequences

Status: accepted
Date: 2026-12-12

## Context

M7 was the last missing editing primitive: reusing a finished sequence inside
another timeline. The renderer already builds a layered plan per sequence, and
the app already switches between pages and tracks, so nesting needs a model
reference plus a recursive expansion, not a second renderer.

## Decision

- L1 adds `ClipSourceKind.sequence` and an optional `Clip.nestedSequenceID`.
  `sourceRange` is a window inside the child sequence; `destRange` places that
  window on the parent timeline. `assetID` remains required by the existing
  JSON shape and holds a generated placeholder for nested clips.
- Schema bumps to v3. The only structural addition is the optional
  `nestedSequenceID`; the decoder accepts v1, v2, and v3 and rewrites older
  documents as v3 on save.
- `Project` validates the whole reference graph: targets exist, there are no
  cycles, depth is at most `Project.maxNestingDepth` (8), and each window is
  inside the child's duration. `Sequence.duration` is the furthest clip end.
- L2 expands a nested clip recursively at plan-build time. Child video tracks
  replace the parent track slot in the layer list, preserving top-first order;
  child audio tracks and embedded audio mix into the parent. Trimming a nested
  clip only changes the window, never the child.
- A nested clip is a placement handle in v3. Speed must be normal; transform,
  animation, blend, transition, audio gain/fades, color, LUT, chroma key, and
  masks must stay at defaults and are rejected otherwise. Those edits belong to
  the child sequence. `audioMode: muted` is allowed and drops all child sound.
- Transitions inside a child render when both sides of the cut are fully inside
  the nested window; otherwise that transition is dropped instead of sampling
  missing frames.
- The app lists sequences in the media pool, inserts one at the playhead,
  double-clicks a nested clip to edit it in place, and shows a breadcrumb to
  return. Undo restores the project and never leaves the editor on a sequence
  that no longer exists.

## Explicit limits

- No group transform, speed ramp, or transition on the nested clip itself yet.
  Those need a nested composite texture (render-to-texture) rather than
  per-layer parameter propagation. Doing them silently per layer would change
  color/blend semantics, so they are rejected.
- Tool schema v4 does not expose insertion of nested sequences. The agent
  surface for nesting is deferred until the L3/L4 agent design is settled; the
  L1/L2 model is ready for those tools.
- Nested sequences share the project frame rate fallback. Mixed-rate child
  sequences keep their own `Sequence.frameRate` in the model, but L2 renders at
  the root sequence rate.

## Consequences

- Reusable intros, outros, and repeated segments are one clip away, and the
  child can still be edited independently.
- Preview, export, scopes, and the color page share one expanded plan, so the
  same nested frame renders identically everywhere.
- `Project.rootSequenceID` lets the app reopen the top-level timeline instead of
  whichever sequence happens to be first in the JSON array.
