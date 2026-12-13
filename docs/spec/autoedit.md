# Auto edit (P1) — spec

Status: P1 and P2 implemented; the P3 planner, the instruction agent, and the
template layer are implemented. Deterministic beat-montage planning,
structural scoring v2, candidate refinement, and headless CLIs. No model or
network call is involved in P1. The transcript/B-roll narrative cut
(`nle-narrative`) lives in `docs/spec/semantic-sidecar.md`; the cloud LLM
gateway and the agent socket protocol live in `docs/spec/agent-sidecar.md`.
Template compilation lives in `docs/spec/templates.md`.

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
validated project. The instruction agent edits an **existing** sequence with
the same 26 tools and one atomic plan per turn; it still does not create
sequences. The tool schema stays v4 because nested-sequence tools were not
approved.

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

`EditScore` carries `evaluator_version = 2` plus:

| Field | Meaning |
|---|---|
| `technical_pass`, `technical_issues` | non-empty video track, at least one shot, positive sequence duration, no zero-length shots |
| `beat_alignment` | strength-weighted match of cuts to beats, `nil` without music or cuts |
| `pacing_fit` | how close the shot-duration distribution is to the style expectation |
| `duration_variation` | coefficient of variation of shot durations |
| `transition_density` | transitions per adjacent shot pair |
| `shot_count`, `shot_durations`, `mean_shot_duration` | facts for reports |
| `jump_cuts` | adjacent same-asset shots whose source gap is under 2 s |
| `text_issues` | deterministic layout problems: unreadable density, collision, outside title-safe |
| `hook_seconds` | seconds until the first cut or text appearance; `nil` when nothing changes |

Version 2 is additive. Version 1 reports decode with neutral values (`0`, `[]`,
`nil`) instead of failing, so old candidate JSON can still be read. Scoring
never decodes media and never calls a model.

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

## Instruction agent

`EditAgent` turns a natural-language instruction into edits on an existing
sequence. It is not a planner: the timeline engine remains the only writer.

| Piece | Behavior |
|---|---|
| `CueSheet` | Stable names for this run: assets `a1…`, tracks `v1…`/`au1…`, clips `c1…`, shots `s1…` in sort order, plus `seq`. |
| `CueResolver` | Expands `{"cue":"s2"}` and asset aliases into canonical tool arguments **before** `ToolPlan` decoding. Unknown cue → `invalid_argument`; never guessed. |
| `MediaUnderstanding` | Per-asset speech lines, pauses, scene boundaries, WPM, CJK/Latin reading units, technical flags, and a token-budgeted prompt digest. All media facts are untrusted data. |
| `EditAgentPrompt` | System prompt lists the 26 tools, invariants, and "plan first, one atomic plan per turn". `TimelineDigest` describes the sequence. |
| `EditAgentSession` | One atomic `ToolPlan` per turn with `expected_timeline_version`; rollback on failure; at most two repair turns; bounded multi-turn transcript. |
| Self-review | Deterministic review of the result (technical pass, findings, hook, jump cuts, text layout) can append at most one corrective turn (`maxReviewRounds`, default 1). |
| Candidates | `--candidates 1...3` re-runs the same request from the base project; results sort by `rank`. |

`rank` is `0` when the technical check fails; otherwise
`0.5 × pacing_fit + 0.5 × beat_alignment − 0.05 × findings.count`, clamped at 0.
It is a deterministic way to pick among model attempts, not an aesthetic score.

## Vision review

`DraftReviewPipeline` is opt-in and runs after the edit, never during the loop:

1. Pick up to `maximumFrames` shots evenly across the primary video track.
2. Sample one frame at each shot midpoint through the same composition used for
   export, write JPEGs to a caller directory (960×540 review size).
3. Send frame **paths** through `critique`; the sidecar attaches them to a
   vision-capable provider.
4. Combine the model's verdict/issues/suggestions with the deterministic
   findings. `needsRevision` is true when an error finding exists or the
   verdict is `revise`; it never auto-applies a fix.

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
  transcript-driven cuts and B-roll retrieval. P3/P7 add cloud planning and the
  instruction agent; both need a key and send no media frames except the opt-in
  review JPEGs.
- Semantic and aesthetic scoring do not exist. Scopes, findings, and probes
  measure technical quality, not taste.
- The tempo grid is constant; 80...180 BPM is the supported range.
- Merge refinement may restart a merged shot at the head of another take; it
  does not preserve the original in-point.
- Beat montage still writes a fresh sequence. The instruction agent edits an
  existing one, but only through the 26 existing tools: it cannot create or nest
  sequences until `docs/spec/agent-tools.yaml` changes with explicit approval.
- One candidate cap of 3 and a hard 8-turn budget keep token spend bounded. A
  larger search would need an explicit budget UI.
- The cue sheet is per run. A cue name is not a durable clip ID and must not be
  stored in a project.
- Vision review shows issues and suggestions; it does not auto-fix. Review
  frames are JPEG files on disk until the caller deletes them.
- The app's 剪辑指令 mode calls the same Swift loop; there is no second agent
  implementation in Python.
