# ADR 0006 — Standard split behavior for insert, overwrite, and ripple

Status: accepted
Date: 2026-12-06

## Context

Insert, overwrite, and ripple can all cut through the middle of an existing
clip. The spec required the clip to be split but did not define the new clip's
identity, and an unstable identity would break undo, agent plans, and later
references. The user explicitly chose standard split semantics on 2026-12-06.

## Decision

- When an edit cuts a clip, the left part keeps the original `ClipID` and the
  right part receives a new UUID.
- If a clip is trimmed only at its start (no left part is produced), the
  remaining part keeps the original ID.
- Insert splits a clip at the insertion point, inserts the new clip, and shifts
  the right part and all later clips right by the inserted duration.
- Overwrite trims or splits existing clips at the destination boundaries and
  does not move later clips.
- Ripple delete removes the range, splits or trims clips at its boundaries, and
  shifts later clips left by the removed duration.
- Only the target track is affected. Track addressing uses `SequenceID` plus
  `TrackID`; clip addressing uses the globally unique `ClipID`.
- An inserted or overwritten clip may receive an explicit `ClipID`; otherwise a
  new one is generated. Split right-hand parts always get a generated UUID.

## Consequences

- The structural result of an edit is deterministic, but generated IDs are not
  stable across repeated executions. Undo must restore a full snapshot, and an
  agent plan must record the IDs returned by the applied edit rather than
  predicting them.
- A future deterministic-ID or caller-supplied-split-ID design would be a
  schema/API change, not a silent behavior change.
- No data migration is needed because no projects have been persisted yet.
- The agent tool schema must expose sequence and track IDs for the three new
  operations, and `trim_clip` must add its destination range before exposure.
