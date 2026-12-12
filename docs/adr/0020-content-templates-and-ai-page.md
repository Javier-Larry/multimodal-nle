# ADR 0020 — Content templates, first-class photos, and the AI conversation page

Status: accepted
Date: 2026-12-12

## Context

The product is an AI-first editor for existing footage, not one vertical. A
camera review (talking head + photos + camera clips + intro/outro) and a vlog
(footage + music, beat cuts) are the two shapes that must work first. The P3
planner produced a flat shot list with no photos, no text, no intro/outro, and
no motion. The AI surface was also a side panel, while the product's core is the
conversation.

## Decision

- Add a template layer as **data plans**, not renderer branches:
  `TemplatePlan` carries speech, visual overlays, text layers, music, and total
  duration. `TemplateCompiler` turns it into ordinary V1/V2/text/audio clips.
  `TemplatePlanner` implements `review` and `vlog`; future templates are new
  planners over the same primitives.
- Photos become first-class without changing L1: `ClipSourceKind.image` already
  exists. `MediaCatalog` now records image kind and pixel size (ImageIO), gives
  images a nominal duration, and the compiler sets `sourceKind: .image` with a
  mirrored source range. Full-frame photos use a transform scale equal to the
  aspect fill factor; no schema bump and no black bars.
- Motion is deterministic keyframes: push-in, pull-out, pan, Ken Burns, fade,
  slide-up, slide-left. They generate normal `ClipAnimation` tracks, so users
  can edit them like hand-made keyframes. The AI chooses **which recipe and
  which shot**, not per-frame values.
- Review: intro (title + host name card), sentence-driven B-roll with
  Chinese-CLIP retrieval, outro. Vlog: beat-synced shot boundaries from
  BeatAnalyzer, music, intro/outro. Text roles live on separate video tracks
  because title and name card overlap in time.
- Score the template with coverage, intro/outro presence, and technical checks.
  Coverage is the fraction of eligible sentences with a matched visual; missing
  matches are warnings, not silent filler.
- Move the AI to a **dedicated conversation page** (fifth page). The toolbar AI
  button opens it. It has chat history, provider settings, stage feedback,
  candidate summary, and apply. Local mode needs no key; cloud mode uses
  Keychain. Applying is one undo step and nothing is written before approval.

## Consequences

- `nle-template` produces the two demo MP4s end to end. Review: 18.5 s, 8
  speech cuts, 9 overlays, 3 text layers, coverage 1.00; sampled photo corners
  are non-black, proving fill. Vlog: 12 s on 128 BPM beats, music, intro/outro.
- The same primitives (photo fill, text animation, motion recipes) are already
  reusable for tutorials/interviews later.
- No L1 schema migration, no new third-party dependency, and the 26-tool schema
  is untouched.
- The conversation page now has a template mode: 测评/Vlog selection, talking
  asset picker, generate, TemplateScore candidate, and one-step apply. The app
  route was verified with a real review export (18 s, coverage 1.00).

## Explicit limits

- One talk asset per review; no chapters or multi-segment structure beyond
  intro/body/outro.
- Motion is a fixed recipe set; no per-character text animation or custom curve
  editor for template output.
- Photos default to fill; a per-photo fit toggle is not exposed yet.
- Vlog uses catalog order and needs music for the beat-synced path; the app
  still lacks a separate music import, so its Vlog mode uses fixed pacing.
- Templates are code planners; user-editable template configuration is later.
