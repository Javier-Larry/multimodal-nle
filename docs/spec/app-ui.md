# App UI — spec

Status: Resolve-style shell plus CapCut-style icon/direct-manipulation pass,
finished in the Nucleus hide/brass instrument visual system. SwiftUI chrome,
AppKit timeline, five pages, media pool with a sequence list, inspector,
preview transform overlay, color scopes, deliver page, project browser,
nested-sequence breadcrumb, onboarding.

The UI is a client of the L1/L2 APIs. It never mutates project state directly:
every control calls a `TimelineDemoModel` method, which applies an L1 operation
with snapshot undo and rebuilds the preview.

## Visual system — Nucleus

The visual language is a restrained Atomic-Age instrument bench: dark oiled
hide, a little brass and brushed aluminium for real hardware, bone typography,
and one cool-lit faceted agent. The palette, type ramp, radii and motion tokens
live in `DesignSystem/InstrumentTokens.swift`; `EditorPalette` (SwiftUI) and
`Palette` (AppKit, used by the custom timeline) are facades over that single
source.

- **Surfaces**: dark hide chassis / raised cards / recessed grooves, and
  near-black glass for the viewer and scopes. A generated seamless hide grain
  (`tools/generate-hide-grain.py` → `Resources/Materials/hide-grain.png`) is
  tiled only on large static chassis surfaces. Lists, cards, curve editors,
  timelines and video/scopes never get grain. Rare stitched seams: the page
  switcher rail and the media-pool header.
- **Metal**: brass is limited to small functional pieces (nameplates, button
  rims, the agent's calibration bezel); silver is used for native slider/rail
  hardware. No large brass panels, screws, fake knobs or animated sheen. The
  Material views use static gradients and 1pt highlights.
- **Text and roles**: bone `#F2E9D8`, linen `#C9B797`, smoke `#A6947A` on hide;
  cadmium `#F3A64D` for the one primary action/export/playhead with dark ink;
  phosphor `#7CE8C5` for the agent, real measurements and connected/streaming
  signals; mercury `#82B8FF` for selection and focus. Body/role contrast is
  checked in `InstrumentTokensTests` (≥4.5:1; brass engraving only on the
  allowed brass faces). `InstrumentTypography` supplies display 28/34, title
  15/20, section 12/16, body 12/17, caption 11/15 and monospaced readouts.
- **Controls**: `InstrumentPrimaryButtonStyle`,
  `InstrumentSecondaryButtonStyle` and `InstrumentQuietButtonStyle` cover the
  common actions. Buttons keep the original control identity and text label;
  native Picker/Slider/Toggle behaviour stays native. Disabled and pressed
  states, button semantics and tooltips are preserved; the shared instrument
  and editor button styles draw a mercury focus ring when keyboard focus is
  present. Native pickers/sliders keep their native focus behaviour.

### Nucleus orb

The agent is a 12-vertex / 30-edge / 20-face icosahedron, projected in pure
Swift (camera 4.2, 36° FOV, depth-sorted faces, hidden-edge ghosts) and painted
in `AgentOrbPainter`: deep cobalt faces, a hot white core, mercury orbit arcs
and phosphor edges. A fixed, muted brass calibration ring and dark well mount
the 152pt welcome orb. Larger orbs draw orbits and edge bloom; compact 20/24pt
live orbs use a simplified crystal without them. Only the 152pt welcome hero
and the 24pt chat header (or 20pt AI panel header) are live; each surface has at
most one live orb. Stage rows, toolbar, browser, AI page-switcher and the static
header mark in the welcome state use the non-animated `AgentOrbMark`.

`TimelineDemoModel.agentOrbActivity` derives four states only from real flags:
`idle` (nothing running), `working` (agent/assistant stage, no streamed text),
`streaming` (streamed text exists) and `attention` (agent/assistant error).
Rates are ~0.06 / 0.16 / 0.24 / 0.03 rev/s with breath 0.16 / 0.26 / 0.38 /
0.12 Hz; speed and glow ease over 250ms and phase is integrated, so activity
changes do not jump. The live orb runs at 30fps when idle/attention and 60fps
while working/streaming; the welcome hero is always an idle 30fps view, while
the live header/panel orb switches to 60fps for working/streaming.
`AgentOrbVisibilityProbe` gates ticks on app active and unhidden, window visible
and not miniaturized and unoccluded, and a non-empty clipped visible rect; the
pure `AgentOrbRunGate` also covers hidden-app, miniaturized-window and Reduce
Motion cases. Reduce Motion draws the fixed still pose; Reduce Transparency
skips edge glow and inner-light layers. Decorative orbs are hidden from
accessibility; the welcome hero has an “AI 助手” label and stage text remains
the source of truth.

The **AI welcome state** is view-only: when the message list is exactly the
seeded assistant greeting and no stage, error, stream, plan, candidate or review
exists, the existing chat scroll shows the orb hero, “今天，想剪出什么？” and
three mode-aware starter chips instead of the greeting bubble. Chips only
prefill existing mode/instruction/template controls and focus the composer;
they never send a request, call a model or touch the timeline. The model seed is
unchanged.

### Layout invariants

This pass is visual only. The five pages, toolbar → page → status → page
switcher stack, HSplitView pane order/min widths, control identities/actions,
and timeline geometry remain unchanged. `CanvasLayout` constants, row rects,
header hit rects and drag/snap/hit-test math are untouched; the timeline only
adopts the warm palette, outlined track badges and dark inlay buttons. Fonts
inside dense canvas labels keep their 9–10pt sizes so geometry cannot drift.

## Pages

| Page | Layout | Purpose |
|---|---|---|
| 剪辑 | media pool + viewer + inspector on top, full-width timeline below | assemble and trim |
| 音频 | audio tracks / viewer / mixer + full-width timeline | gain, fades, original audio |
| 调色 | clips / viewer / effect chain, bottom primaries + scopes | grade and key |
| 交付 | render settings / summary / export history | render H.264/HEVC/ProRes |
| AI 对话 | chat history + composer + generation settings | state intent, generate a candidate, apply |

A bottom page switcher selects the page. Fusion, Fairlight, multicam, title and
effects libraries, and node graphs are intentionally absent.

## Project browser

- Shown on launch; lists recent `.mnle` files plus new/open actions.
- Opening resolves assets through `ProjectDocumentStore`. Missing assets are
  reported in the status bar and do not block the timeline.
- A project opens on `Project.rootSequenceID` (the sequence no other sequence
  references), not on whichever child is stored first.
- Recent paths are stored in `UserDefaults`, capped at 8.

## Media pool
- Missing files from a loaded project appear in a “缺失素材” section with a
  per-file relink button. Relinking refreshes URL, duration, and kind without
  touching clips or effects.


- Grid of 160×90-ish cards: async first-frame thumbnail, filename, duration.
- Double-click appends the asset to the selected video track; the first append
  replaces the synthetic sample timeline.
- Import accepts movie types and uses a security-scoped URL from the panel.
- The 序列 block above the grid lists every sequence with clip count and
  duration. `+` creates a V1/A1 sequence and opens it; other rows offer 插入
  (place at the playhead) and 打开 (edit it).

## Viewer and transport

- 16:9 AVPlayer surface, message overlay for unavailable preview.
- Transport: jump to start, −1s, play/pause (space), +1s, scrub, timecode
  `HH:MM:SS:FF` at the project frame rate.
- No fake audio meters: the transport shows real peak levels from the
  `AVAudioEngine` tap while playback is active.

## Timeline

- Custom `NSView`; `CanvasLayout` owns pixels-per-second, scroll offset, frame
  duration, row geometry, and header-button geometry.
- Track header (178 px): V1/A1 badge, name, clip count, mute/lock/hide buttons.
- Video clips draw a thumbnail strip; audio clips draw peaks extracted at
  50 samples/second. Missing data draws a gradient or center line, never a fake
  waveform.
- Clip badges: speed, grade, LUT, key, mask, animation, transition.
- Zoom: slider (4…120 px/s) plus pinch; horizontal scroll from the trackpad.
- Snapping: clip edges, playhead, zero, then frame grid; can be toggled off.
- Existing tools remain: insert/overwrite/ripple/trim, razor, slide/slip,
  markers, track add/remove.

## Icons and direct manipulation

- Primary actions use an SF Symbol plus a Chinese label; tooltips carry the
  shortcut. There are no icon-only mystery buttons.
- The preview shows a bounding box for the selected clip: drag inside to move,
  corners to scale, the top handle to rotate. Center guides appear near the
  middle. Each gesture commits once and creates one undo entry.
- The player uses `controlsStyle = .none`; transport lives in a shared
  `TransportBar` so the overlay cannot fight inline player controls.
- Screen eyedropper uses the system `NSColorSampler` and writes a real key color.
- A help panel lists shortcuts, a feature map, and the features that do not
  exist yet. A three-step onboarding overlay runs once.

## Timeline direct manipulation

- Selected clips show trim handles at both edges; dragging an edge trims while
  keeping the speed ratio and asset bounds. Stills/text have no asset bound and
  can be extended; the timeline toolbar also has a 延长 (+60s) action.
- Dragging the clip body slides it; Shift/Option drag slips its source window.
- Media pool cards drag into a video track with a drop indicator; the clip is
  inserted at the drop time.
- Right-clicking a clip opens split/delete/speed/animation/color/key/mask/audio.
- Empty timelines draw a "drag media here" hint.
- Nested clips draw the child sequence's name and a 序 badge. Double-clicking
  one enters the child sequence; a breadcrumb above the toolbar shows the path
  and returns to any ancestor.
- Trimming a nested clip changes only its window. The window is clamped to the
  child sequence's duration, so it can never request frames the child lacks.

## Inspector

- Tabs: 基本 / 调色 / 抠像 / 遮罩 / 动画 / 音频, each with an icon and label.
- Sliders use a local draft and commit on release: one gesture, one undo entry.
- Numeric fields and reset actions use the same L1 setters as the agent tools.

## Stills, text, and stickers

- Import accepts movies and images. Images and stickers become 3-second still
  clips with a three-second default; trimming an edge can extend them freely.
- Text is created from the top toolbar. Content, font, size, color, alignment,
  stroke, and background stay editable in the 文字 inspector tab.
- The built-in sticker panel bundles a small Twemoji subset (CC-BY 4.0) and can
  import PNGs.
- Image and text layers keep transform keyframes, color, LUT, key, and masks.

## Nested sequences

- A nested clip is a placement handle: the inspector shows the child name,
  window, placement, and a sound toggle, plus a button to enter the child.
- Transform, color, key, mask, animation, speed, and transition controls are
  not offered on nested clips; those edits live inside the child sequence.
- Preview, export, the color page, and scopes all use the same project-aware
  composition plan, so a nested frame renders identically on every page.
- The help panel lists the remaining limits: no group transform or transition
  directly on a nested clip, and the agent tool schema does not place nested
  sequences yet.

## Audio page

- Track list with mute and add-track actions; video tracks that carry embedded
  audio stay visible for context.
- Mixer panel: original-audio toggle, gain, fades, volume automation.
- Timeline spans the full width at the bottom; the playhead follows playback.
- No fake level meters; real metering still needs an audio tap.

## Playback follow

- While playing, a 30 Hz timer reads `AVPlayer.currentTime`, updates `editTime`,
  and scrolls the timeline when the playhead leaves the visible range.
- Reaching the end pauses and clears the playing state.

## Manual keyframes

- Any animatable transform property can be keyed at the playhead.
- The curve canvas plots clip-local time against value; points are draggable,
  selectable, and deletable. Easing is chosen per selected keyframe.
- Stabilization samples frames with Vision translation registration and writes
  inverse position keyframes; the source file is untouched.

## Color page
- Lift/gamma/gain exposes R/G/B sliders for shadows, midtones, and highlights.
  Shot matching samples the selected clip and the previous clip on the same
  track, then writes a bounded exposure + per-channel gain grade.
- Masks expose a smoothing slider (0…1 Chaikin corner cutting) and an
  “编辑形状” editor: drag vertices on a 16:9 canvas, generate cubic handles, and
  drag either handle. Apply commits one mask update.
- The clip inspector has “慢→快 / 快→慢” presets, a five-point draggable speed
  curve (compiled to ordinary clips, total duration unchanged), “冻结帧”
  (renders the playhead frame to PNG and inserts an image clip at 1/2/3/5 s),
  and “倒放” (re-encodes the source window backwards at the project frame rate
  with reversed audio; it keeps the source display resolution and the clip
  timing/effects).


- Clip strip selects the grading target.
- Primaries: temperature/tint wheel plus exposure/contrast/saturation/temperature/
  tint sliders and LUT controls.
- Effect chain cards show the real grade → LUT → key → mask order.
- Scopes: `FrameSampler` renders the current composition at the playhead;
  `ScopeAnalyzer` produces luma waveform and Cb/Cr vectorscope bins. Drawing is
  real data; a missing asset shows a hint instead of a blank fake scope.

## Deliver page
- Exports can be started immediately or queued. The queue and history persist
  across launches; interrupted exports reload as failed with a reason.


- Preset picker (抖音 / 小红书 / YouTube / B站 / 视频号 / ProRes), output path.
- Export goes through `SequenceExporter`; progress and cancel update the current
  job.
- Export queue and history persist across launches; interrupted exports reload
  as failed with their original reason.

## AI conversation page

- The toolbar AI button opens the dedicated **AI 对话** page (fifth page).
- Until the first request, the chat scroll shows the Nucleus welcome state
  (152pt orb, calibration ring, headline and three mode-aware starter chips)
  instead of the seeded greeting bubble. Starter chips only prefill existing
  controls and focus the composer; they never send, apply or mutate the model.
- Left: chat history with user/assistant bubbles, generation stage, candidate
  summary, apply button. Right: provider picker, model/key settings, theme,
  style, pacing, duration, media count.
- The preview is DeepSeek-only. Template mode is local and needs no key; free
  theme and 剪辑指令 modes stay disabled until a DeepSeek key is verified and
  connected in Keychain. Errors are shown verbatim; nothing is applied without
  the button.
- Template mode: pick 测评/Vlog/教程/访谈/宣传片, pick the talking-head asset for
  narration templates, optionally pick imported music, set title/host/tagline/
  style/pacing/duration, and toggle typewriter titles, subtitles, and music
  ducking; generate, inspect TemplateScore, apply as a new sequence, or append
  it after the current timeline. The media import panel accepts audio files for
  the music list. Free-theme mode keeps the provider/key planner. Template
  generation is local and needs no key; both apply paths are one undo step.
- 剪辑指令 mode runs the tool-loop agent on the current sequence:
  - provider/model/key come from the same settings gear; local mode is rejected
    because the agent needs a cloud or custom endpoint;
  - the mode picker has **先计划 / 开剪**. 先计划 is a read-only pass with only
    `get_timeline` and optional `web_search`, and writes no candidate. Its plan
    appears in a plan card with **放弃计划** and **按计划开剪**; the latter runs
    the same instruction through 开剪. A plan card never implies an edit was
    made;
  - 1/2/3 candidates; the streaming assistant text appears in a bubble while
    the turn runs, then candidate cards show rank, shot count/duration, token
    usage, a disclosure with every tool call and result, and the deterministic
    findings;
  - **应用（可撤销）** replaces the current sequence in one undo step. Other
    sequences are not copied over; the user's manual work outside this sequence
    stays untouched;
  - **视觉复审** is explicit, samples up to 4 frames, and spends tokens; the
    result shows verdict, score, issues, and suggestions. It never auto-applies
    a fix;
  - **全部放弃** clears candidates without touching the project.
  - when the transcript budget is exceeded, old tool results (and older
    assistant prose) are compacted locally for the next model turn; the
    candidate or plan card shows the compaction count and characters saved.
- **我的模板** saves/loads named parameter presets (template, title, host,
  tagline, style, pacing, duration, typewriter/subtitles/ducking). Music and
  assets stay project-specific. Presets are stored in UserDefaults.
- The sidebar shows the current selection and a **只重剪这一段** button for
  B-roll/visual clips. It replaces the shot, keeps timing/effects, and is one
  undo step; narration/text clips are rejected with a reason.

## Autosave and recovery

- The editor writes a recovery document every 5 seconds when the project or
  asset table changed, to
  `~/Library/Application Support/MultimodalNLE/Recovery/autosave.mnle`.
- An explicit save clears the recovery copy; the user file stays authoritative.
- The project browser shows a recovery banner when the file exists and loads it
  as an unsaved project. Autosave never overwrites a user file.
- The timer only starts from the editor view, so model-only tests do not write
  to Application Support.

## Non-goals

- Titles, transitions library, effects browser, Fusion, Fairlight, multicam.
- Node graph until an effect DAG exists.
- True color wheels, secondary qualifiers, and per-region grades beyond the
  lift/gamma/gain sliders.
- Real-time audio meters.


## Auto edit

P1/P2 also have headless CLIs (`nle-autocut`, `nle-narrative`) for reproducible
runs. P3 adds the in-app entry described above. Template and AI planner
candidates can be applied as a new sequence or appended after the current
timeline; the 剪辑指令 agent edits the current sequence in place. All apply paths
are one undo step. Creating/nesting sequences from the agent still needs a
tool-schema change and is not in v1.
