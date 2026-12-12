# Auto edit (P1) — spec

Status: P1 implemented; P2 narrative mode implemented. Deterministic
beat-montage planning, structural scoring, candidate refinement, and a headless
`nle-autocut` CLI. No model and no network call is involved in P1. The transcript
/ B-roll narrative cut (`nle-narrative`) lives in
`docs/spec/semantic-sidecar.md`. The LLM planner is P3 and not implemented.

This document is the contract for `packages/AutoEdit` and the evaluation types
in `packages/EditTools`. It does not change `docs/spec/agent-tools.yaml`: the
tool schema stays at v4 with 26 tools.

## Why three layers

Tools let an agent mutate the timeline. They do not decide what to cut, and
they do not tell the agent whether the cut is any good. P1 adds the missing
two layers for one restricted creative mode (beat montage):

| Layer | Owner | Output | Deterministic |
|---|---|---|---|
| Execution | `EditTools`, `TimelineCore` | validated `Project` | yes |
| Planning | `AutoEdit.BeatMontagePlanner` | `EditPlan` (data, no tool calls) | yes, seeded |
| Evaluation | `EditTools.StructuralEvaluator` | `EditScore` | yes, versioned |

The planner never emits tool calls and never touches pixels. It picks media,
in-points, and durations; `EditPlanCompiler` turns the plan into a fresh,
validated project. When auto-edit later edits an existing timeline, the same
plan will be compiled into an atomic `EditTools` plan; P1 writes a new sequence
because the tool schema has no `create_sequence` yet and the agent surface is
still being designed.

## Creative brief

High-level intent, not instructions:

```json
{
  "title": "自动踩点混剪",
  "style": "energetic",
  "pacing": "fastCut",
  "music_asset_id": "…",
  "target_duration": { "num": 15, "den": 1 },
  "platform": "horizontal16x9",
  "must_include": ["…"],
  "max_candidates": 4,
  "seed": 42
}
```

- `style`: `energetic` / `cinematic` / `vlog` / `documentary`. Scales the
  expected shot length.
- `pacing`: `fastCut` / `moderate` / `slowBurn`. Selects the rhythm pattern
  family and the expected duration distribution.
- `target_duration` is a `RationalTime`. Durations are never floating-point
  seconds in the model.
- `must_include` pins media, not timeline positions: clips do not exist before
  the edit.
- `max_candidates` is 1...8. `seed` makes the candidate set reproducible.
- A brief without music cannot drive a beat montage; the planner rejects it.

## Edit plan

```json
{
  "name": "候选 2 · 节奏 1-1-2",
  "target_duration": { "num": 15, "den": 1 },
  "shots": [
    {
      "asset_id": "…",
      "source_in": { "num": 0, "den": 1 },
      "duration": { "num": 15, "den": 32 }
    }
  ],
  "music": {
    "asset_id": "…",
    "source_in": { "num": 0, "den": 1 },
    "duration": { "num": 15, "den": 1 },
    "gain": 1
  },
  "seed": 43
}
```

- Shot durations must sum exactly to `target_duration` (rational arithmetic).
- `source_in + duration` must not exceed the asset duration; the compiler
  rejects out-of-range slices with `sourceOutOfRange`.
- Video clips are compiled with `audioMode: muted`; the music bed is an A1 clip
  spanning `[0, target_duration)`. Each cut gets an orange marker named `切点`.
- `cutTimes` is the cumulative end of every shot except the last. Beat alignment
  scores exactly those instants.

## Beat analysis

`AutoEdit.BeatAnalyzer` (AVFoundation + Accelerate):

1. Decode the music to mono 22 050 Hz float samples with `AVAssetReader`.
2. Compute a spectral-flux onset envelope (Hann window 1 024, hop 512), subtract
   a local mean, half-wave rectify, normalize to 0...1.
3. Search beat periods directly in 80...180 BPM, scoring the onset envelope at
   every candidate phase, then refine around the coarse winner. This avoids the
   octave errors of autocorrelation, which fold 128 BPM into 62 and drift across
   a 15 s montage.
4. Emit `BeatGrid { bpm, beat_period, beats[] }` with strengths, reporting beat
   times at the window centre so onsets are not reported one hop early.

The grid is deterministic for the same file. Constant tempo is assumed; tempo
ramps are out of scope.

## Score

`EditScore` carries `evaluator_version = 1` plus:

| Field | Meaning |
|---|---|
| `technical_pass`, `technical_issues` | non-empty video track, at least one shot, positive sequence duration, no zero-length shots |
| `beat_alignment` | strength-weighted match of cuts to beats, `nil` without music or cuts |
| `pacing_fit` | how close the shot-duration distribution is to the style expectation |
| `duration_variation` | coefficient of variation of shot durations |
| `transition_density` | transitions per adjacent shot pair |
| `shot_count`, `shot_durations`, `mean_shot_duration` | facts for reports |

### Beat alignment

- Tolerance is `min(half a frame, 60 ms)`. At 30 fps that is 16.7 ms.
- A cut within tolerance of a beat earns `1 - distance / tolerance`.
- A cut within tolerance of a half-beat earns `0.6 × (1 - distance / tolerance)`
  so musical off-beat cutting is recognized, not punished as a miss.
- Quality is averaged with beat strength as the weight. Landing exactly on a
  medium-strength beat still counts as aligned; missing a strong beat costs
  more than missing a weak one.
- Without music or with fewer than two shots the score is `nil`, never a fake 1.

### Pacing fit

Absolute uniformity would push every style toward the same rhythm. Instead the
target distribution depends on the brief:

| Pacing | Target mean | Target variation |
|---|---|---|
| fastCut | 0.9 s × style factor | 0.25 |
| moderate | 2.0 s × style factor | 0.30 |
| slowBurn | 4.0 s × style factor | 0.40 |

Style factors: energetic 0.85, vlog 1.0, cinematic 1.25, documentary 1.35.

`pacing_fit = sqrt(gaussian(log(mean), log(targetMean), 0.45) ×
gaussian(variation, targetVariation, 0.45))`, clamped to 0...1.

### Gates

`EditScoreGates.beatMontage` requires technical pass, beat alignment ≥ 0.8, and
pacing fit ≥ 0.55. Failing gates do not block writing the files, but the CLI
exits non-zero and the report lists every failure. Nothing is delivered as
"passed" when it is not.

## Loop

1. Planner builds `max_candidates` plans. Variants differ in rhythm pattern,
   seeded media order, and seeded in-points.
2. Compiler builds one immutable `Project` per candidate; evaluation reads only
   the timeline and the beat grid. No frame is rendered during search.
3. Ranking: `0` when the technical check fails, otherwise
   `0.65 × beat_alignment + 0.35 × pacing_fit`.
4. Refinement is a bounded greedy search over beat-preserving local moves:
   slide a cut one beat, merge two shots, split a shot by one beat. Merge and
   split change the shot count, so the mean shot length can move; sliding alone
   cannot. A move must improve the rank by more than 0.005; at most 6 steps.
5. Only the winner is compiled to `.mnle`, exported, and probed.

The export probe (L2 `FrameSampler`) checks container duration (±0.15 s),
dimensions, and mean luma at 10/50/90 % of the cut. Three black samples fail the
run. This is the only step that decodes rendered frames.

## CLI

```bash
swift run --package-path packages/AutoEdit nle-autocut \
  --music tools/.cache/p1-media/p1-music.wav \
  --assets tools/.cache/p1-media/p1-shot-1.mov,tools/.cache/p1-media/p1-shot-2.mov \
  --style energetic --pacing fastCut --duration 15 \
  --output tools/.cache/p1-demo.mp4 \
  --project tools/.cache/p1-demo.mnle \
  --report tools/.cache/p1-demo-report.json
```

Options: `--assets` (comma separated, repeatable), `--asset`, `--music`
(required), `--style`, `--pacing`, `--duration`, `--platform`, `--candidates`,
`--seed`, `--must <filename>` (repeatable), `--frame-rate`, `--output`,
`--project`, `--report`, `--help`.

Outputs:

- an `.mnle` project with a fresh sequence, V1 montage, A1 music, cut markers;
- an H.264 MP4 at the platform size;
- a JSON report containing the brief, BPM, beat count, every candidate's score,
  the winner plan, the refinement trace, gate failures, and the export probe.

Determinism: same brief, media durations, beat grid, and seed produce the same
plans, scores, and refinement trace. Evaluator version is recorded so old
scores are not silently compared with new ones.

## Demo media

`tools/demo/make-p1-media.swift` synthesizes six distinct 4 s 1280×720 clips and
an 18 s 128 BPM music bed (kick, tick, snare, hats, bass). No download and no
licensing. Expected result for the command above on 128 BPM: about 24 shots with
alignment 1.00 and pacing fit ≥ 0.85 after two merges.

## Limits

- P1 is restricted creativity: music + a media pool → a beat montage. P2 adds
  transcript-driven cuts and B-roll retrieval in a separate CLI; there is still
  no LLM planner.
- Semantic and aesthetic scoring do not exist. Scopes and probes measure
  technical quality, not taste.
- The tempo grid is constant; 80...180 BPM is the supported range.
- Merge refinement may restart a merged shot at the head of another take; it
  does not preserve the original in-point.
- Auto-edit currently writes a fresh sequence instead of editing an existing
  one. Applying a plan to an existing timeline needs `create_sequence`/nested
  tools, which are deliberately deferred to the L3/L4 design.
- The app has no auto-edit button yet; the CLI is the P1 entry point.
