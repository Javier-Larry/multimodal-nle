# Semantic sidecar (L3) — spec

Status: P2 implemented. Local transcription (faster-whisper `small`), shot
detection, Chinese-CLIP visual embeddings, and a Unix-domain-socket JSON API.
No cloud call and no frame crosses the socket: the sidecar reads the media file
itself and returns metadata, transcript, and embeddings queries.

## Layering

| Component | Responsibility |
|---|---|
| `packages/AutoEdit` | owns the loop, starts/stops the sidecar, plans and scores the cut |
| `services/semantic` | Python 3.12 sidecar: decode, transcribe, detect shots, embed, index |
| socket | newline-delimited JSON at `tools/.cache/run/semantic.sock`, mode 0600 |
| cache | `tools/.cache/semantic/` and model weights inside the repository |

The sidecar is started per run by `SemanticSidecar` (`uv run --project
services/semantic python -m semantic`) and shut down when the run ends. There is
no TCP listener, no persistent daemon, and no shell/exec method.

## Models

| Purpose | Model | Size | Notes |
|---|---|---|---|
| speech | `small` via faster-whisper (CTranslate2 int8, CPU) | ~464 MB | VAD + word timestamps |
| text/image retrieval | `OFA-Sys/chinese-clip-vit-base-patch16` | ~718 MB | pinned revision `36e679e…` |

Why not SigLIP2: the public `google/siglip2-base-patch16-256` checkpoint stores a
convolutional patch embedding, while `transformers` ≥4.50 instantiates a linear
one; `from_pretrained` refuses to load without `ignore_mismatched_sizes`, which
would silently reinitialize the vision tower. Chinese-CLIP is a drop-in for the
retrieval job, is well supported, and is stronger for Simplified Chinese
queries. ADR 0018 records the substitution.

Weights and caches stay inside the repository:

```bash
export HF_HOME="$ROOT/tools/.cache/huggingface"
export HF_HUB_CACHE="$HF_HOME/hub"
export TORCH_HOME="$ROOT/tools/.cache/torch"
export HF_ENDPOINT=https://hf-mirror.com   # huggingface.co is unreachable here
```

`tools/env.sh` sets these. First use downloads the weights into
`tools/.cache/semantic/{whisper,chinese-clip}`; later runs load them offline.

## Methods

Request: one JSON object per line. Response: one JSON object per line.
`result` is omitted or `{}` for methods without a payload.

| Method | Params | Result |
|---|---|---|
| `ping` | — | `{version}` |
| `status` | — | `{version, indexed_assets, indexed_scenes}` |
| `analyze_asset` | `path`, `asset_id`, `transcribe`, `embed` | `{asset_id, path, duration, transcript[], scenes[], embedded_scenes, whisper_model, embed_model}` |
| `search` | `query`, `top_k`, `exclude_asset_ids` | `{query, matches[]}` |
| `shutdown` | — | `{}` and the server exits |

`transcript` segments carry `start`, `end`, `text`, and `words[]` (`start`,
`end`, `text`). `scenes` carry `index`, `start`, `end`. Matching is normalized
cosine similarity over Chinese-CLIP vectors.

```json
{"method":"analyze_asset","path":"/abs/talk.mov","asset_id":"…","transcribe":true,"embed":false}
{"method":"search","query":"蓝色让人冷静","top_k":5,"exclude_asset_ids":["…"]}
```

Errors are `{ok:false, error:{code, message}}`. Codes include `invalid_request`,
`not_found`, `invalid_path`, `unreadable`, `no_audio`, `no_video`, `model_error`.

## Analysis details

- **Audio** decodes through PyAV to mono float32 16 kHz. No external ffmpeg
  binary is required. Whisper runs with `language=None`, beam 5, VAD, and word
  timestamps.
- **Shot detection** samples the video every 0.5 s, computes an 8-bin RGB
  histogram per sample, and cuts when the mean total-variation distance exceeds
  0.35 or a shot reaches 8 s. Shots shorter than 0.35 s merge into the previous
  one.
- **Embeddings** use one frame at each shot midpoint. Vectors are L2-normalized,
  cached in `.npz` next to a metadata JSON.
- **Cache invalidation** is by fingerprint (absolute path + size + mtime). A
  changed file recomputes; no stale transcript or vector is reused.
- **Index** is an in-memory matrix with brute-force cosine search, rebuilt from
  each `analyze_asset` call. A few thousand scenes fit easily; LanceDB remains
  deferred until the library outgrows this.

## P2 narrative cut

`NarrativePlanner` (AutoEdit) turns the analysis into a plan:

1. Split whisper segments into phrases at `。！？!?；;` or a pause >0.35 s.
2. Drop filler-only phrases (嗯/啊/呃/… after stripping punctuation).
3. Pad each cut by 0.05 s before and 0.08 s after the words, keep ≥0.3 s, and
   enforce a 0.02 s gap between cuts. Optional `--duration` trims the tail.
4. Place speech cuts back-to-back on V1 with embedded audio (pauses removed).
5. For every speech cut ≥0.8 s, query Chinese-CLIP with the phrase text. Pick
   the best unused scene from another asset, center an overlay on V2 covering
   at most 65 % of the cut and at most 4 s, and mute it. The overlay keeps the
   phrase label.
6. `NarrativeCompiler` builds V2 (B-roll) over V1 (speech), adds a `B-roll`
   marker per overlay, and validates the project.

Scores:

- `transcript_coverage` = overlays / speech cuts eligible for an overlay
  (≥0.8 s). Gate ≥0.9.
- `visual_relevance` = `(mean cosine + 1) / 2`, so a cosine of 0.2 maps to 0.6.
  Gate ≥0.6. Raw cosine is reported as `mean_cosine`.
- Technical gate: non-empty speech, positive timeline, no zero-length clips.

`SemanticRelevanceEvaluator` (AutoEdit, `SemanticRelevance.swift`) generalizes
the same `(cosine + 1) / 2` normalization for any natural-language query over
the sidecar's existing `search` results (`SemanticMatch`); it returns `nil`
when the sidecar is unavailable or there are no matches and never blocks an
edit. `NarrativeScore.visualRelevance` uses the same shared normalization.

## CLI

```bash
swift tools/demo/make-p2-media.swift tools/.cache/p2-media

swift run --package-path packages/AutoEdit nle-narrative \
  --talk tools/.cache/p2-media/p2-talk.mov \
  --broll tools/.cache/p1-media/p1-shot-1.mov,tools/.cache/p1-media/p1-shot-2.mov \
  --output tools/.cache/p2-demo.mp4 \
  --project tools/.cache/p2-demo.mnle \
  --report tools/.cache/p2-demo-report.json
```

Outputs a `.mnle` (V2 B-roll over V1 speech), an H.264 MP4, and a JSON report
with the transcript plan, per-overlay queries/scores, gates, and the export
probe. The demo uses generated speech (macOS `say`) and the P1 color clips; the
queries resolve to the matching color shots.

## Limits

- One talking asset per run; no diarization, speaker switching, or face-aware
  framing.
- No subtitle burn-in or caption tool yet; transcript exists only in the report
  and in the plan.
- Scene detection is color-histogram based; fast flashes can over-split and
  low-contrast cuts can merge.
- Whisper may emit Traditional Chinese; the planner converts labels to
  Simplified with the built-in ICU transform, but the raw transcript in the
  report keeps what the model produced.
- No music bed, ducking, or automatic pause tightening beyond the cut list.
- B-roll retrieval reuses a scene only when every candidate is already used.
- The app has no semantic or auto-cut button yet; P3 adds the in-app entry and
  the user-keyed LLM planner.
