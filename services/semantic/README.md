# Semantic sidecar (L3)

Local, offline-first analysis for the auto-edit loop.

- **Speech**: faster-whisper `small` (CTranslate2 int8, VAD, word timestamps).
- **Shots**: PyAV decoding + RGB-histogram cut detection (no external ffmpeg).
- **Retrieval**: Chinese-CLIP ViT-B/16 image/text embeddings, normalized cosine.
- **Transport**: Unix-domain-socket JSON lines (`tools/.cache/run/semantic.sock`),
  started on demand by the Swift `SemanticSidecar`; no TCP, no shell methods.
- **Cache**: `tools/.cache/semantic/` (transcripts, scenes, `.npz` vectors, model
  weights). Fingerprints invalidate changed files.

Contract: `docs/spec/semantic-sidecar.md`. Model choices and the SigLIP2 →
Chinese-CLIP substitution: `docs/adr/0018-semantic-sidecar.md`.

```bash
source tools/env.sh
cd services/semantic
uv run ruff check . && uv run mypy --strict . && uv run pytest
uv run python -m semantic --socket ../.cache/run/semantic.sock
```

First run downloads the weights into `tools/.cache/semantic` via
`HF_ENDPOINT=https://hf-mirror.com` (set by `tools/env.sh`).
