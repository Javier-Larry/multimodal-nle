# ADR 0008 — AI-first, versioned tool call engine

Status: accepted
Date: 2026-12-09

## Context

The human UI drives edits through `TimelineDemoModel` methods, but that is not a
contract an agent can rely on: it has no stable envelope, no optimistic
versioning, and no atomic multi-call transaction. The user explicitly made the
AI tool surface the primary interface and the human UI secondary. The existing
`docs/spec/agent-tools.yaml` only described `trim_clip` and `get_timeline`, and
`trim_clip` still lacked the destination range required by L1.

## Decision

- Add `packages/EditTools`, a headless package that depends only on L1
  (`TimelineCore`) and never imports UI or AVFoundation.
- One tool call is an envelope:
  `{ "tool": ..., "arguments": {...}, "expected_timeline_version": N }`.
  Multi-call transactions use a separate plan envelope with a `plan_id`.
- The document owns a monotonic `timeline_version`. Every successful mutation
  increments it exactly once. A version mismatch returns `version_conflict`
  without changing the document. `get_timeline` is read-only: it ignores the
  expected version, returns the current snapshot, and never increments.
- Every mutation is atomic. A multi-call `plan` applies to a working copy; any
  failure rolls back all earlier calls and leaves both the project and version
  untouched. A successful plan increments the version once, not once per call.
- Errors use stable codes: `invalid_argument`, `not_found`, `version_conflict`,
  `invariant_violation`, `internal_error`. Messages carry details for the model.
- The initial tool set covers the whole existing edit surface: `get_timeline`,
  `insert_clip`, `overwrite_clip`, `ripple_delete`, `trim_clip`, `split_clip`,
  `slide_clip`, `slip_clip`, `add_marker`, `remove_marker`, `add_track`,
  `remove_track`, `update_track`. `trim_clip` now takes both `source_range` and
  `dest_range`.
- `docs/spec/agent-tools.yaml` remains authoritative. Swift argument types and
  the JSON schema must be changed together.
- Transport (MCP or local HTTP) is deliberately not part of this decision; the
  IPC choice is still open. `ToolEngine` is transport-agnostic and exposes
  `apply(callJSON:)` / `apply(planJSON:)` for a future server.

## Consequences

- Agents can plan against a known `timeline_version`, execute atomically, and
  recover from conflicts without guessing.
- Generated IDs are returned explicitly (`clip_ids`, `marker_id`, `track_id`),
  so a plan can reference results of earlier calls.
- The UI is no longer the source of truth for edit semantics; it can eventually
  be rebuilt on top of the same engine.
- Export is not a tool yet because it needs L2 and a file destination policy.
  It will be added with the compositor/export milestone.
- The MCP/HTTP transport and per-launch auth remain to be designed under the
  unresolved IPC decision.
