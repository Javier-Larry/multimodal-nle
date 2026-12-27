# Content templates — spec

Status: P4/P5 implemented. Five structured templates (`review`, `vlog`,
`tutorial`, `interview`, `promo`) plus the reusable motion/text/photo primitives
they are built from. Templates are data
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
- **promo**: visual-only marketing cut on beats, with title, optional tagline
  card, and an outro; no talking-head required.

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
  "subtitles": [],
  "music_asset_id": null,
  "duck_music": false,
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

**Typewriter titles** are a composition, not a shader: the compiler measures
each title line with CoreText and emits one text clip per character, each on its
own track with 55 ms stagger and a 180 ms fade. Positions are normalized against
a 1920×1080 reference, so the effect is resolution-independent. Explicit line
breaks are supported (lines are stacked and centered); cap: 32 visible
characters.

**Subtitles** are generated from the same speech cuts that feed the narration
track: each sentence is split near punctuation into lines of at most 16
characters, and each line's destination range is proportional to its character
count. They are ordinary `.text` clips on a `文字 · subtitle` track at
`positionY = -0.36` with a 48% black background, so the existing compositor
burns them into preview and export. No subtitle shader or sidecar call exists.

**Music ducking** writes audio automation on the music clip: gain 1.0 outside
narration, 0.4 during each speech range, with 150 ms/200 ms ramps. Because it is
`ClipAudioSettings.volumeKeyframes`, the user can see and edit it in the audio
inspector. Ducking is only added when the plan has narration and music.

## Compiler

`TemplateCompiler` builds:

- one video track per text role (`title`, `nameCard`, `outro`, `chapter`,
  `subtitle`) because title, name card, and subtitles overlap in time; a track
  may not contain overlapping clips.
- `V2 · B-roll` for review overlays (sorted by destination time).
- `V1 · 口播` for review/tutorial/interview speech, or `V1 · 画面` for
  vlog/promo.
- `A1 · 音乐` when music is present (gain 0.22 for narration templates, 0.9 for
  vlog/promo), with ducking keyframes when narration exists.
- still clips use `sourceKind: .image` with source range mirrored to the
  destination; text clips use `sourceKind: .text` with a `ClipText`.

No L1 schema change was needed: `ClipSourceKind.image`/`.text`, `ClipText`, and
`Clip.transform`/`animation` already exist.

## Scoring

`TemplateScore` checks: technical validity, transcript coverage (sentences with
a matching visual), intro present, outro present, overlay count, total duration,
optional blueprint conformance (`blueprintFit`/`blueprintFindings` from the
template's `EditBlueprint`), and optional music-structure alignment and
energy-density fit when `TemplatePlan` carries a deterministic
`MusicStructure`. `TemplateGates.standard` requires coverage ≥0.8, intro, and
outro. The CLI exits non-zero when a gate or the delivery check fails; the
report lists every failure and the latest `DeliveryCheckReport`.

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

- **模板**: pick 测评/Vlog/教程/访谈/宣传片, pick the talking-head asset for
  narration templates, optionally pick imported music, set title/host/style/
  pacing, “标题逐字出现”, “生成口播字幕”, and “口播时压低音乐”
  (promo also takes a tagline), then generate. Template generation has no
  duration control or fixed target: the planner derives length from the
  imported material. The page calls
  `TemplatePlanner`/`TemplateCompiler` through `TimelineDemoModel`, shows the
  `TemplateScore` (coverage, intro/outro, B-roll count, warnings), and applies
  the result as one undo step.
- **只重剪这一段**: select a B-roll/visual clip and press the button in the AI
  parameter tray. The model swaps in the next same-kind asset, keeps the destination
  window and effects, and records one undo step. Narration and text tracks are
  protected.
- **追加到当前时间线**: template and free-theme candidates can be appended
  after the current sequence instead of becoming a new sequence. Generated
  tracks are offset, clip IDs regenerated, video tracks placed on top, and the
  merge is one undo step.
- **我的模板**: named presets persist template/title/host/tagline/style/pacing/
  duration/typewriter/subtitles/ducking; assets and music stay project-specific.
- **自由主题**: the P3 theme planner / cloud planner with provider settings and
  Keychain key.

Template generation is local and needs no key. The app path was verified end to
end: 5 photos + 3 camera clips + a 19 s talking-head asset produced an 18 s
review (coverage 1.00) and exported `tools/.cache/p4-app-demo.mp4` with video
and audio tracks.

## Limits

- Review/tutorial/interview support one talk asset.
- Re-cut swaps among same-kind assets in filename order; it is not semantic
  retrieval and does not re-plan a sentence.
- Subtitles are sentence-aligned and split by characters; no word-level karaoke
  timing, style presets, or SRT sidecar yet.
- Motion recipes are fixed presets, not an arbitrary animation editor.
- Promo copy is user-supplied; the planner does not generate marketing text.
- Vlog/promo use catalog order; theme-ranked ordering is future work.
- The AI page's template mode is deterministic retrieval + templates; cloud
  models are used by the free-theme mode, not to generate template shots.
- Tutorial steps use text markers (首先/然后/接下来/最后…) and fall back to
  every third sentence; this is not model-based semantic step detection.
  Interview shows one speaker name card, not diarized speaker switches.
- Templates are code-level planners; user-editable template configuration comes
  later.
