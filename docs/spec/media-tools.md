# Media tools — media-aware tool layer

Status: implemented (2026-12-20). `packages/MediaTools` provides
`MediaToolEngine`, `MediaToolCatalog`, and the `nle-media-tools` CLI. It depends
on TimelineCore, EditTools, RenderPipeline, and AutoEdit; it shares the
`expected_timeline_version`, `ToolResult`, and structured-error contract with
`EditTools`, which remains free of AVFoundation/Vision imports. It exposes 13
media tools (one read-only analysis tool added in schema v6); together with the
30 pure tools in `EditTools`, the 2 AutoEdit host tools (`terminal`,
`web_search`) and the 12 App-local capability tools the agent tool surface is 57 tools (schema v8).

Read-only tools (`analyze_music_structure`, `measure_loudness`,
`measure_audio_levels`, `track_targets`, `generate_supplemental_clip`,
`plan_creative_edit`, `generate_3d_text`) do not check or increment the
timeline version. Mutating tools are atomic: on any error the project and
version stay unchanged; on success the version increments once. The 13 media
tools plus the 30 pure `EditTools` tools, the 2 AutoEdit host tools
(`terminal`, `web_search`, schema v7+) and the 12 App-local capability tools
make 57 agent tools total.

## Tools

| Tool | Kind | Arguments | Result |
|---|---|---|---|
| `analyze_music_structure` | read-only | optional `asset_id`, `clip_id`, or `sequence_id` (default first sequence's first audio clip) | `asset_id`, `structure` (`MusicStructure`: bpm, beat_period, beats_per_bar, duration, sections with label/energy/confidence, phrase_boundaries, confidence), `bpm`, `section_count`, `confidence` |
| `measure_loudness` | read-only | `clip_id` or `sequence_id` (default first) | EBU R128 report object (`integrated_lufs`, `true_peak_dbtp`, `sample_peak_dbfs`, `momentary_max_lufs`, `short_term_max_lufs`, `loudness_range_lu`, format/duration) |
| `measure_audio_levels` | read-only | `clip_id` | peak and loudness levels of the clip asset |
| `normalize_clip_loudness` | mutating | `clip_id`, optional `target_lufs` (default -14) | `applied_gain`, `target_lufs`, `report`; returns `invariant_violation` when boosting is required or loudness is undefined |
| `remove_silence` | mutating | `clip_id`, optional `threshold_db`, `margin`, `minimum_silence`, `minimum_kept` | `removed_ranges`, `removed_seconds`, `threshold_db`; ripples removed ranges across all tracks of the sequence |
| `track_text` | mutating | `text_clip_id`, optional `target` (`face`/`rect`/`point`), `follow_scale`, `smoothing_radius`, `simplify_tolerance` | `target_video_clip_id`, `keyframe_count`, `tracked_samples`, `lost_samples` |
| `track_mask` | mutating | `clip_id`, `mask_id`, optional `target`, `smoothing_radius`, `simplify_tolerance` | `keyframe_count`, `tracked_samples`, `lost_samples` |
| `track_targets` | read-only | `clip_id`, `targets` array, optional `include_samples` | `paths` array with sample/lost counts, first/last center, optional samples |
| `generate_supplemental_clip` | read-only | `kind`, `title`, `duration_seconds`, optional `subtitle`, `width`, `height`, `output_path`, `seed` | rendered `.mov` path, kind, duration, frame count |
| `plan_creative_edit` | read-only | `topic`, `duration_seconds`, optional `tone`, `style`, `pacing`, `seed`, `max_concepts`, `music_asset_id` | scored concepts with hook/logline/beats/generated kinds/edit notes |
| `apply_creative_edit` | mutating | same as plan plus optional `concept`, `output_directory` | `sequence_id`, selected slug/title/hook/logline/score, generated clip paths, concepts |
| `generate_3d_text` | read-only | `text`, `duration_seconds`, optional `style`, `width`, `height`, `fps`, `material`, `camera_move`, `extrusion_depth`, `chamfer_radius`, `glow_intensity`, `accent`, `background_color`, `transparent_background`, `font_name`, `output_path` | rendered `.mov` path, preset/material/camera, matched keywords, summary, duration/frame count, dimensions/fps, transparency, accent, geometry |
| `apply_3d_text` | mutating | same as `generate_3d_text` plus optional `sequence_id`, `start_seconds` | `sequence_id`, `track_id`, `clip_id`, `asset_id`, rendered path, preset/material/camera, keywords, summary, durations, transparency, geometry |

Target objects: `{"kind":"face"}` or `{"kind":"rect","x":…,"y":…,"width":…,"height":…}`
or `{"kind":"point","x":…,"y":…}`, all normalized to the top-left origin.

## Behavior notes

- `remove_silence` maps `SilenceDetector.analyze(url:)` keep spans into the
  clip's source window, converts them to destination ranges through speed, and
  calls `Project.rippleDeletingRanges`. Locked tracks reject the whole plan.
- `normalize_clip_loudness` multiplies the clip's linear gain by
  `LoudnessReport.attenuationGain(toTarget:)` (<= 1); clip fades and volume
  automation are preserved.
- `measure_loudness` with no `clip_id` builds the sequence composition and
  measures the mixed audio through `LoudnessAnalyzer.analyze(plan:assets:)`
  without writing a file. Exports also attach a `LoudnessReport` to
  `ExportResult` and show it in the deliver page job message.
- `analyze_music_structure` is deterministic and local (AVFoundation +
  Accelerate): tempo, beat period, 4/4 bar grouping, labeled sections
  (`intro`/`lowEnergy`/`build`/`peak`/`breakdown`/`outro`/`unknown`) with
  energy and confidence, and phrase boundaries. Low confidence is advisory and
  never a hard gate. The same analysis is exposed to planners/evaluators as
  pure `MusicStructure` in `EditTools`.
- `track_text` writes ordinary `ClipAnimation` position/scale keyframes
  (see `TextTracking`); `track_mask` writes `ClipMask.keyframes` translating
  the seeded polygon; `track_targets` tracks each requested target in order and
  fails the call if any target cannot be tracked.
- CLI:

```bash
nle-media-tools --project in.mnle --tool measure_loudness \
  --arguments '{"clip_id":"…"}' --output out.mnle
```

## Creative direction and supplemental clips

`SupplementalClipRenderer` draws deterministic video clips purely in code
(CoreGraphics + CoreText → AVAssetWriter H.264) for kinds `titleCard`,
`gradientLoop`, `countdown`, `quoteCard`, and `accentSweep`. They are ordinary
`.mov` assets and work with every existing timeline/render path.

`CreativeDirector` generates one concept per archetype (痛点-反转-方案、数字清单
倒计时、感官蒙太奇、对比实测、第一人称故事、反常识破题) up to `max_concepts`,
picks footage per beat, fills missing beats with supplemental clip specs,
writes hooks/loglines/captions/CTAs/edit notes, and scores concepts on hook
strength, structure, variety, feasibility, and pacing. `compile` renders the
needed supplemental clips and builds a regular `Project` with picture, text
overlay, and optional music tracks. `nle-creative` runs the same pipeline from
the command line (`--topic --duration --assets --music --output --report`).

`plan_creative_edit`, `generate_supplemental_clip`, and `apply_creative_edit`
expose the same capabilities as media tools; `apply_creative_edit` appends the
compiled sequence to the project and registers generated assets atomically.

## 3D text (SceneKit → ProRes 4444)

`RenderPipeline` owns a pure-data `Text3DSpec` (text ≤80 chars in ≤4 lines of
≤32 chars, optional installed `fontName`, material preset `chrome`/`gold`/
`metal`/`glass`/`neon`/`matte`, camera move `pushIn`/`pullOut`/`orbit`/`tilt`/
`dramatic`, accent and background colors, extrusion depth 0.02...1, chamfer
0...0.25, glow 0...3, transparent background default, even 64...4096 dimensions,
duration ≤120 s, 1...120 fps). `Text3DSceneBuilder` extrudes `SCNText` per line
with bevel and PBR materials, adds a gradient lighting environment plus key/
fill/rim lights, frames the content, and poses the camera per frame. Explicit
missing fonts are rejected; the default is PingFang SC Semibold (falling back
to system font).

`Text3DRenderer` renders the SceneKit scene offscreen through `SCNRenderer`
into a BGRA Metal-backed `CVPixelBuffer` and writes a ProRes 4444 `.mov` via
`AVAssetWriter`. Transparent backgrounds use an alpha-0 clear color; opaque
pixels round-trip through ProRes 4444 at 254/255 alpha and the exported video
composites over footage with the normal Metal compositor without changing the
L1 model or adding a clip kind. Camera animation is computed from frame
progress with an absolute look-at transform, and SceneKit time stays fixed at
zero so drawing order does not affect the result.

`AutoEdit.Text3DDirector` maps style keywords deterministically:
霓虹/赛博/科技/未来 → `neon` (pink accent for 粉/pink), 铬/银/金属/镜面 →
`chrome`, 金/奢华/高端 → `gold`, 玻璃/水晶/透明 → `glass`, 拉丝/钛/机械/工业 →
`metal`, 极简/白/哑光 → `matte`; 环绕/旋转 → `orbit`, 推进/推近/zoom →
`pushIn`, 拉远/后拉 → `pullOut`, 上摇/下摇/摇移 → `tilt`, 斜/动感/冲击 →
`dramatic`. No match falls back to `chrome` + `orbit`. `nle-text3d` is the CLI
(`--text --duration [--style] [--width] [--height] [--fps] [--solid]
[--background] [--accent] [--font] [--output] [--report]`).

`generate_3d_text` (read-only) renders to a file. `apply_3d_text` (mutating)
renders first, then adds a video track named `3D 标题` at index 0, inserts the
clip at `start_seconds` (default 0), registers the generated asset, and
increments `timeline_version` once. If insertion fails the rendered file is
removed and the project/version stay unchanged. `nle-media-tools` now saves
`engine.assets` (including newly registered generated assets) into `--output`,
so an applied 3D title can be reopened and exported directly.

## Verified

- `packages/MediaTools/Tests/MediaToolsTests`: catalog names (13 media tools),
  clip/sequence loudness, attenuation vs boost rejection, silence ripple
  removal, mask path tracking, multi-target tracking, text tracking keyframes,
  audio levels, supplemental clip generation, creative planning/application,
  deterministic music-structure analysis (read-only, no version bump, missing
  asset error), and 3D text generation/application (top-track insertion, asset
  registration, real `.mov` output, atomic rejection on bad input/unknown
  sequence/version conflict).
- End-to-end overlay was checked with `nle-text3d` → `nle-media-tools --tool
  apply_3d_text` → `nle-export`: the transparent neon title appears over the
  underlying project for exactly its clip duration and disappears afterward
  (`tools/.cache/text3d-overlay.mp4`).
