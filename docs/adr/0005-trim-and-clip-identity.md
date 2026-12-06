# ADR 0005 — Trim ranges and global clip identity

Status: accepted
Date: 2026-12-06

## Context

`trim_clip` is the first edit operation. The spec defined the outcome ("adjust
source and destination ranges together") but not how to choose the destination
position, and clip IDs were only guaranteed unique within a track. The agent
tool addresses a clip by `clip_id` alone, so an ambiguous lookup would make the
tool unreliable.

The user explicitly chose on 2026-12-06:

- The caller supplies both the new source range and the new destination range.
- Clip IDs are unique across the whole project.

## Decision

- `Project.trimmingClip(_:sourceRange:destRange:)` replaces a clip's two
  ranges. Both durations must match; the clip ID, asset, sequence, and track do
  not change.
- The operation rejects a destination that overlaps a neighbor. It never trims
  a neighbor implicitly and never converts to a ripple edit.
- `Project` validates global clip-ID uniqueness. Track-level duplicate checks
  remain as a fast local guard.
- `TimelineEditError` reports `clipNotFound(ClipID)` or
  `invalidClip(TimelineModelError)`; the wrapped error identifies the exact
  model invariant that failed.

## Consequences

- An agent can resolve a clip from `clip_id` without a track or sequence ID.
- Moving a clip between tracks needs a different operation and is out of scope
  for v0.
- The tool schema still has `new_in`/`new_out`; its implementation must also
  choose a destination range (or the schema must grow that field) before the
  agent tool is exposed.
- There are no persisted projects yet, so no data migration is needed.
