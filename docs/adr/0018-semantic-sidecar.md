# ADR 0018 — Semantic sidecar stack and Chinese-CLIP substitution

Status: accepted
Date: 2026-12-12

## Context

P2 needs local speech recognition, shot detection, and text→image retrieval so
the auto-edit loop can cut a talking-head video and place relevant B-roll. The
constitution requires local models by default, repository-local caches, no TCP
listener, and no frames over IPC. The initial plan named SigLIP2 for visual
embeddings.

## Decision

- Run the semantic service as a Python 3.12 sidecar over the Unix domain socket
  from ADR 0014. Requests are newline-delimited JSON; the sidecar opens media by
  path and never receives frames.
- Decode audio and video with **PyAV** inside the sidecar. No external ffmpeg
  binary is installed.
- Transcribe with **faster-whisper `small`** (CTranslate2 int8, CPU, VAD, word
  timestamps). The model is ~464 MB and is cached under
  `tools/.cache/semantic/whisper`.
- Replace SigLIP2 with **Chinese-CLIP ViT-B/16** for text/image retrieval.
  Reasons:
  - the public SigLIP2 checkpoint stores convolutional patch-embedding weights,
    while `transformers` ≥4.50 instantiates a linear layer; forcing the load
    with `ignore_mismatched_sizes` would silently reinitialize the vision tower;
  - Chinese-CLIP is strongly aligned with the product's primary language and is
    well supported by the pinned transformers version.
  The checkpoint is pinned to a complete revision and cached under
  `tools/.cache/semantic/chinese-clip` (~718 MB).
- Keep embeddings and metadata next to the model cache, keyed by a fingerprint
  of the media path, size, and mtime. The index is an in-memory cosine matrix
  loaded from `.npz`. LanceDB is deferred; a few thousand scenes need no
  database process.
- Configure `HF_HOME`, `HF_HUB_CACHE`, `TORCH_HOME`, and the Hugging Face mirror
  in `tools/env.sh`, so weights never land outside the repository.
- Normalize transcript labels to Simplified Chinese with the built-in ICU
  transform in `NarrativePlanner`; do not add an OpenCC dependency.
- Score the P2 cut with `transcript_coverage` (overlay-eligible speech cuts with
  B-roll) and `visual_relevance = (cosine + 1) / 2`. Gates: 0.9 and 0.6.

## Consequences

- `nle-narrative` runs end to end locally: analyze the talking asset, analyze
  each B-roll asset, plan, score, compile V2-over-V1, export, and probe.
- Demo result: 19.3 s of speech becomes a 13.9 s cut (fillers and pauses
  removed), 7 contextual overlays, coverage 1.00, relevance ≈0.70; the exported
  13.9 s MP4 passes the probe.
- First run downloads ~1.2 GB of weights into the repo cache; subsequent runs
  load offline in seconds. This is the only new download in P2 and matches the
  approved whisper-small + visual embedder budget.
- The tool schema stays at v4; semantic analysis is internal to the auto-edit
  loop until P3 designs the agent-visible surface.

## Explicit limits

- No diarization, face tracking, subtitle burn-in, music bed, or pause
  tightening beyond the cut list.
- Scene detection is histogram based; rapid flashes can over-split shots.
- Whisper may emit Traditional Chinese; only the planner labels are normalized,
  the raw transcript is preserved in the report.
- Chinese-CLIP replaces SigLIP2 only for retrieval; if a compatible SigLIP2
  checkpoint or a Core ML port lands later, the interface
  (`image_embedding`/`text_embedding`) makes the swap local to `models.py`.
