# ADR 0004 — L1 v0 model scope

Status: accepted
Date: 2026-12-06

## Context

The initial spec draft listed bins, effects, keyframes, and transitions, but the
v0 product scope only needs a single sequence with one video track and one audio
track. Implementing those deferred objects now would require inventing parameter
schemas and asset-library behaviour that no feature uses yet. The project also
needed decisions on ID representation and frame-rate ownership before the first
model types could be written.

The user explicitly chose the following on 2026-12-06:

- IDs are UUID-backed.
- Effects and keyframes are deferred.
- Bins are deferred.
- Frame rate is a project default with an optional per-sequence override.

## Decision

- `AssetID`, `SequenceID`, `TrackID`, and `ClipID` are distinct UUID-backed
  value types. JSON uses a lowercase UUID string.
- v0 models `Project`, `Sequence`, `Track`, and `Clip` only.
- Bins, effects, keyframes, transitions, and the persistent asset registry are
  deferred. L1 stores only `AssetID`; the App/L2 asset resolver owns paths,
  bookmarks, and metadata.
- `Project.frameRate` is required. `Sequence.frameRate` is optional; `nil`
  inherits the project value.
- Model initializers validate uniqueness, clip duration equality, clip ordering,
  non-overlap, and positive frame rates.

## Consequences

- The v0 JSON shape is smaller and has no placeholder effect/bin fields.
- Adding effects, keyframes, transitions, or bins later is an additive schema
  change that needs a spec update and a migration/ADR review.
- Asset bounds cannot be validated in L1 because L1 has no asset metadata.
- There are no persisted v0 projects yet, so this initial model needs no data
  migration.
