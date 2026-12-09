# ADR 0007 — Multi-track timeline and JSON schema v2

Status: accepted
Date: 2026-12-09

## Context

M1 finished the single-track edit toolset. M2 adds real multi-track editing:
video tracks stack, audio tracks mix, and each track needs a name plus mute,
hide, and lock flags. Track flags are additive on the wire, but the project
schema, the track order contract, and the edit enforcement rules change
together, so this is the single planned migration window before the compositor
and keyframe work.

The user explicitly approved continuing M2 on 2026-12-09.

## Decision

- `Project.currentSchemaVersion` becomes `2`.
- `Sequence.tracks` is the display order. Video tracks earlier in the array
  render on top of later ones; audio tracks are all mixed. Video tracks are
  added at index 0 (top), audio tracks at the end (bottom).
- `Track` gains four fields with defaults: `name: String = ""`,
  `isMuted: Bool = false`, `isHidden: Bool = false`, `isLocked: Bool = false`.
  JSON omits a field when it holds its default, so tracks without custom flags
  keep the v1 byte shape.
- Decoding accepts `schemaVersion` 1 or 2. A v1 project is upgraded in memory
  with the defaults above and re-encodes as v2. `ProjectJSON.migrateToCurrent`
  exposes the same path for persisted files. Other versions are rejected.
- Every clip edit on a locked track returns `trackLocked(TrackID)` instead of
  mutating anything. Locking does not block marker edits.
- Removing a track that still contains clips returns `trackNotEmpty(TrackID)`;
  an edit must never silently discard media.
- L2 flattens visible video layers with topmost-wins semantics into one
  composition track, preserving gaps. Hidden video tracks are skipped. Muted
  audio tracks are skipped; every other audio track becomes its own
  `AVMutableCompositionTrack` so AVFoundation mixes them.
- Keyframes, generators, and effects are not part of v2. They will be optional
  additive fields in a later change; optional fields do not require another
  breaking migration.

## Consequences

- v1 projects load and save as v2. A v2 file cannot be read by a v1 build; no
  downgrade path is provided.
- Agents must address tracks with `SequenceID` + `TrackID`; track IDs remain
  unique only within a sequence.
- Topmost-wins is deterministic and testable, but it is not alpha blending. The
  Metal compositor milestone replaces this flattening with real layering.
- Track order is now a semantic contract. Reordering tracks changes which video
  is visible, so the agent tool layer must expose and validate order explicitly.
- Existing edit semantics and global clip identity are unchanged; M1 tools keep
  working on any unlocked track.
