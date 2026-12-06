# Python sidecar: semantic layer (v0 scaffold)

This service is intentionally empty of ML code in the scaffold.

v0 scope:

- Accept a media file path from the app (sidecar reads the file directly; no frames cross IPC).
- Produce transcript segments with local Whisper-compatible model.
- Return structured metadata over localhost HTTP or a Unix socket.
- No CLIP/SAM/LanceDB integration yet.

See `docs/spec/semantic-layer.md`.
