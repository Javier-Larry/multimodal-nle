# Content templates — spec

Status: P4/P5 implemented. Four structured templates (`review`, `vlog`,
`tutorial`, `interview`) plus the reusable motion/text/photo primitives they are
built from. Templates are data
plans, not code branches: the planner picks and orders content, the compiler
turns it into ordinary timeline clips.

## Why templates

The product is not one vertical. Camera reviews, vlogs, tutorials, interviews,
and promos share the same primitives but differ in structure and pacing. P4
implements two templates that cover the two most common shapes:

- **review**: spoken script is the spine; photos and camera clips illustrate it;
  intro, host name card, outro.
- **vlog**: visual-first, music-driven beat cuts, title card and outro.
- **tutorial**: review body plus “第 N 步” chapter labels every third sentence.
- **interview**: review body plus one persistent speaker name card across the
  body; the intro does not repeat the name card.

The engine (photos, text, motion, intro/outro, scoring) is reusable; future
templates are new configurations/planners, not a new renderer.

## Plan

`TemplatePlan` is pure data:

```json
{
  "title": "相机测评：色彩与快门",
  "template": "review",
  "speech": [
    {
      "asset_id": "talk", "source_range": {"start":0,"end":2.98},
      "dest_range": {"start":2.4,"end":5.38}, "kind": "video",
      "motion": "none", "muted": false, "base_scale": 1
    }
  ],
  "overlays": [
    {
      "asset_id": "photo", "source_range": {"start":0,"end":2.98},
      "dest_range": {"start":2.4,"end":5.38}, "kind": "image",
      "motion": "kenBurns", "muted": true, "base_scale": 2.22
    }
  ],
  "texts": [
    {
      "content": "相机测评：色彩与快门",
      "dest_range": {"start":0.35,"end":2.4},
      "role": "title", "position_y": -0.18, "entrance": "slideUp"
    }
  ],
  "music_asset_id": null,
  "total_duration": {"num":37,"den":2},
  "warnings": []
}
```

## Review template

1. Whisper/word timestamps become sentence cuts (`SpeechCutter`): fillers and
   pauses removed, labels normalized to Simplified Chinese.
2. Intro: 2.4 s visual (best match for the title) + title text + optional host
   name card, both animated.
3. Body: speech on **V1** with embedded audio. For every sentence ≥0.8 s, search
   the visual index (photos and videos) with the sentence text; place the best
   unused scene on **V2** starting at the sentence, capped at 6 s. No match
   produces a warning and a coverage hit.
4. Outro: 2.2 s visual + “感谢观看”, fading in.
5. Photos are full-frame: `base_scale` is the aspect fill factor (a 4:5 photo in
   16:9 gets ≈2.22×), so no black bars. Motion is Ken Burns by default.

## Vlog template

1. Visuals only; music (optional in v0) is a `music_asset_id`.
2. Intro 1.6 s, outro 2.0 s; body fills the target duration.
3. If beats are supplied (BeatAnalyzer), cuts land on beats: fastCut 1 beat per
   shot, moderate 2, slowBurn 4. Without beats, shots use the style/pacing mean.
4. Visuals cycle through the catalog; photos get Ken Burns and a fill scale,
   videos alternate push-in and pan.
5. Title and outro text are placed on the intro/outro clips.

## Motion and text

Motion recipes are deterministic keyframe generators applied to normal clips:

| Recipe | Keyframes |
|---|---|
| pushIn | scale base → base×1.08 |
| pullOut | scale base×1.08 → base |
| panLeft/right | positionX ±0.03 |
| kenBurns | scale base×1.02→1.09 + positionY 0.012→−0.012 |
| fade | opacity 0→1 |
| slideUp | positionY base+0.09→base + opacity |
| slideLeft | positionX 0.18→0 + opacity |

They are ordinary `ClipAnimation` tracks, so the user can edit them like any
hand-made keyframe. No new render path is involved.

**Typewriter titles** are a composition, not a shader: the compiler measures the
title line with CoreText and emits one text clip per character, each on its own
track with 55 ms stagger and a 180 ms fade. Positions are normalized against a
1920×1080 reference, so the effect is resolution-independent. Cap: 18 visible
characters.

## Compiler

`TemplateCompiler` builds:

- one video track per text role (`title`, `nameCard`, `outro`, `chapter`) because
  title and name card intentionally overlap in time; a track may not contain
  overlapping clips.
- `V2 · B-roll` for review overlays (sorted by destination time).
- `V1 · 口播` for review speech, or `V1 · 画面` for vlog.
- `A1 · 音乐` when music is present (gain 0.22 for review, 0.9 for vlog).
- still clips use `sourceKind: .image` with source range mirrored to the
  destination; text clips use `sourceKind: .text` with a `ClipText`.

No L1 schema change was needed: `ClipSourceKind.image`/`.text`, `ClipText`, and
`Clip.transform`/`animation` already exist.

## Scoring

`TemplateScore` checks: technical validity, transcript coverage (sentences with
a matching visual), intro present, outro present, overlay count, total duration.
`TemplateGates.standard` requires coverage ≥0.8, intro, and outro. The CLI exits
non-zero when a gate or the export probe fails; the report lists every failure.

## CLI and demo

```bash
swift tools/demo/make-template-photos.swift tools/.cache/p4-photos

swift run --package-path packages/AutoEdit nle-template \
  --template review --talk tools/.cache/p2-media/p2-talk.mov \
  --assets tools/.cache/p4-photos/sample-1.png,... \
  --music tools/.cache/p1-media/p1-music.wav \
  --title "相机测评：色彩与快门" --host "小林" \
  --output tools/.cache/p4-review-demo.mp4
```

Demo results (2026-12-12):

- review: 18.5 s, 8 speech cuts, 9 overlays (7 body + intro + outro), 3 texts,
    coverage 1.00, intro/outro present; photo corners are non-black (fill).
- vlog: 12.0 s, 11 visual shots on 128 BPM beats, music, title/outro; gate and
    export probe pass.
- App review route: 18.0 s, coverage 1.00 → `p4-app-demo.mp4` (video+audio).
- App Vlog route with imported music + typewriter: 10.0 s, 9 shots →
  `p4-app-vlog-demo.mp4`.

## AI surface

The app has a dedicated **AI 对话** page (fifth page; toolbar AI button opens
it). It offers two modes:

- **模板**: pick 测评/Vlog/教程/访谈, pick the talking-head asset for non-Vlog
  templates, optionally pick imported music, set title/host/style/pacing,
  duration, and “标题逐字出现”, then generate. The page calls
  `TemplatePlanner`/`TemplateCompiler` through `TimelineDemoModel`, shows the
  `TemplateScore` (coverage, intro/outro, B-roll count, warnings), and applies
  the result as one undo step.
- **自由主题**: the P3 theme planner / cloud planner with provider settings and
  Keychain key.

Template generation is local and needs no key. The app path was verified end to
end: 5 photos + 3 camera clips + a 19 s talking-head asset produced an 18 s
review (coverage 1.00) and exported `tools/.cache/p4-app-demo.mp4` with video
and audio tracks.

## Limits

- Review supports one talk asset and no chapter markers yet.
- Motion recipes are fixed presets, not an arbitrary animation editor.
- Photos are full-frame by default; per-photo fit/fill toggle is not exposed.
- Vlog uses catalog order; theme-ranked ordering and music import in the app are
  future work.
- The AI page's template mode is deterministic retrieval + templates; cloud
  models are used by the free-theme mode, not to generate template shots.
- Tutorial/interview variants differ in text layers and pacing, not in a fully
  separate narrative model yet.
- Templates are code-level planners; user-editable template configuration comes
  after the two templates stabilize.
