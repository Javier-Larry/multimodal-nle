# ADR 0017 — Auto-edit planning and evaluation loop

Status: accepted
Date: 2026-12-12

## Context

The headless tool engine gives an agent hands: it can insert, trim, and grade
clips. Full auto-editing also needs two layers that tools cannot provide: a way
to turn vague intent into constrained candidates, and a deterministic way to
tell whether a cut is any good. Without evaluation the loop is open: the agent
executes once and ships whatever came out.

Creative quality is subjective, but technical and structural quality can be
measured. P1 therefore starts with the one mode where both are tractable:
music + a media pool → a 15 s beat-synced montage.

## Decision

- Introduce `CreativeBrief` as structured intent (style, pacing, music, target
  duration, platform, must-include media, seed). The planner only searches
  inside this constraint space; it never generates pixels or tool calls.
- Add `EditPlan` as the planning data: an ordered list of (asset, source in,
  duration) plus a music bed. `EditPlanCompiler` turns it into a fresh project
  through L1 constructors. The 26-tool schema stays unchanged; the compiler is
  the deterministic execution step and every candidate is a branch of an
  immutable `Project` value.
- Put the evaluator in `packages/EditTools` as pure data in/data out. No media
  decoding, no model, versioned (`EditScore.evaluatorVersion`). The same
  timeline and beat grid always produce the same score.
- Score structure, not taste: beat alignment and style-conditioned pacing fit.
  Technical checks hard-gate delivery; structural scores rank candidates; the
  aesthetic layer stays with the user.
- Detect tempo and beats in Swift with Accelerate (spectral flux + direct
  period/phase search) instead of adding librosa. This keeps P1 free of new
  dependencies, model downloads, and network calls.
- Search with a bounded loop: generate candidates, score, greedily refine the
  winner with beat-preserving moves (slide/merge/split), stop at 6 steps or
  0.005 improvement. Rank uses only timeline data, so no render happens during
  search.
- Render once, for the winner. The export probe checks duration, dimensions,
  and sampled luma. Failures are reported and the command exits non-zero.

## Why these details

- **Pacing is style-conditioned.** Rewarding absolute duration uniformity would
  drive a fast cut and a slow burn toward the same average rhythm, which is the
  mediocrity this layer is meant to avoid.
- **Half-beat credit.** Beat-aligned off-beat cutting is a deliberate musical
  choice; scoring it as a miss would fight the editor.
- **Strength is a weight, not a ceiling.** A cut exactly on a medium beat is
  aligned. Missing a strong beat costs more than missing a weak one.
- **Direct period search instead of autocorrelation.** Autocorrelation locks
  onto every other beat and folds into the wrong tempo; on a 128 BPM track that
  drifts by ~0.25 s across 15 s, which destroys the structural score.
- **Merge/split refinement.** Sliding a cut preserves the shot count and hence
  the mean shot length; only merging or splitting can move the distribution
  toward the brief's target.
- **Probe only the winner.** A full export takes far longer than scoring every
  candidate; ranking must not depend on rendering.

## Consequences

- A reproducible pipeline exists end to end: brief → candidates → scores →
  refinement → `.mnle` + MP4 + JSON report. `nle-autocut` demonstrates it on
  generated media with alignment 1.00 and pacing fit ≈ 0.99.
- Structural regressions are detectable: evaluator versions and scores are in
  the report; determinism makes diffs meaningful.
- The tool schema and agent prompt are untouched, so no drift check updates are
  required.
- P2 (transcription + B-roll retrieval) can reuse the same score, gates, and
  loop; only the planner and the semantic scores get added.
- P3 (LLM planner, in-app UI) plugs in by producing `CreativeBrief` and
  `EditPlan` over the Unix-domain socket; it does not need the tool schema to
  grow except for `create_sequence`/nested placement.

## Explicit limits

- No semantic or aesthetic scoring. There is no transcription, embedding, or
  shot-relevance term yet.
- Tempo is assumed constant within 80...180 BPM; tempo ramps and free-time music
  are out of scope.
- Auto-edit writes a new sequence; it does not yet apply a plan to an existing
  timeline because there is no `create_sequence` tool and nested placement is
  still deferred.
- Animated/bezier masks, speed ramps, and group transforms on nested clips
  remain out of scope.
