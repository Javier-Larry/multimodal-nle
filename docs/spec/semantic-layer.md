# Semantic Layer (L3) — v0 spec

Status: draft for scaffold. The Python service contains no ML code yet.

L3 is a Python sidecar. It reads media files directly from disk and returns
structured metadata. Frames and audio samples do not cross the IPC boundary.

## v0 scope

- Index one media file at a time.
- Produce transcript segments with a local Whisper-compatible model.
- Return segment timestamps, text, language, and model metadata.
- Run entirely locally by default.

CLIP embeddings, SAM segmentation, scene detection, and LanceDB search are
deferred until the transcript path is stable.

## Process boundary

- The sidecar is a separate process; it does not link into the app.
- Transport: localhost HTTP or a Unix domain socket (decision pending).
- The app passes a file path plus a security-scoped bookmark when sandboxed.
- The sidecar opens the media itself. Do not serialize decoded frames.
- All request/response models are pydantic models. The schema must stay in sync
  with the Swift-facing spec.

## Draft API

```text
POST /v1/index
  { asset_id, path, language? }
  -> { job_id }

GET /v1/jobs/{job_id}
  -> { status, progress, result? }

result:
  { asset_id, language, model, segments: [
      { start: rational, end: rational, text }
  ] }
```

Times in the result use the same rational representation as the timeline.
Human-readable seconds may be added later, but are never the source of truth.

## Storage

- v0 may keep job results in memory or a local JSON file.
- LanceDB is the target vector store, embedded in the sidecar; no DB server.
- Do not write caches outside the app's data directory or the repo during
  development.

## Privacy

- Local models by default.
- Cloud inference is opt-in and must be explicit in the UI.
- Never upload media or transcripts without a visible, per-action consent.

## Out of scope for v0

- CLIP/SAM, scene detection, speaker diarization, translation.
- Remote model calls.
- Cross-asset semantic search.
