# ADR 0013 — Resolve-style page shell for the editor UI

Status: accepted
Date: 2026-12-10

## Context

The first UI was a single scrolling demo: toolbar, preview, timeline, status
line. Every feature worked, but the information architecture was not an editor.
There was no media pool, no page separation, no timeline zoom/scroll, no track
controls, and the inspector competed with the preview for vertical space.

The reference is DaVinci Resolve's page model. The goal is not to clone its
feature set, only its spatial grammar: pages for different tasks, a fixed media
pool, a large viewer, a right inspector, and a bottom timeline with real track
headers.

## Decision

### Pages

- Three pages: `剪辑` (edit), `调色` (color), `交付` (deliver), selected from a
  bottom page switcher.
- Fusion, Fairlight, multicam, title/effects libraries, and node graphs are not
  represented. Buttons that do nothing are worse than absent buttons.
- A launch project browser lists recent `.mnle` documents and offers new/open.

### Layout

- Edit page: media pool (left) / viewer + timeline (center) / inspector (right).
- Color page: clip strip (left) / viewer + primaries (center) / effect chain and
  scopes (right).
- Deliver page: render settings (left) / summary (center) / export history
  (right).
- SwiftUI owns the chrome. The timeline remains a custom `NSView`; it is the
  interactive hot path and needs frame-level drawing, zoom, and scrolling.

### Timeline v2

- `CanvasLayout` gains pixels-per-second, scroll offset, frame duration, and
  shared header-button geometry.
- Clips draw real video thumbnails and real audio peaks. Both are generated
  asynchronously by `MediaPreviewCache`; missing data falls back to a gradient
  or a center line, never synthetic waveforms.
- Track headers expose mute/lock/hide buttons with their own hit testing.
- Zoom is a slider plus magnify gesture; horizontal scroll comes from the
  trackpad. Snapping prefers clip edges, the playhead, and zero, then frames.

### Color page honesty

- The engine has one linear chain (grade → LUT → key → mask), so the page shows
  effect-chain cards instead of a fake node graph.
- The color wheel maps to the two existing chroma parameters: X = temperature,
  Y = tint. Lift/gamma/gain wheels require a new L1 grading model and are not
  faked.
- Scopes read the rendered composition through a new L2 `FrameSampler` and the
  existing `ScopeAnalyzer`. They are real frame data, not a placeholder.

### Deliver page and assistant

- Export uses `SequenceExporter` with the selected platform preset.
- Render history is in-memory; a persistent queue arrives with a render manager.
- The assistant panel is a shell: it states that L4 is not connected and keeps
  the send button disabled. No fake conversation.

## Consequences

- All existing model setters, undo, preview, and agent tools remain the source
  of truth. The UI is a client of the same operations.
- Thumbnails, peaks, and scope frames are derived data and never enter project
  JSON or L1.
- The page model gives the AI assistant a natural home without mixing chat into
  the editing canvas.
- Remaining UI work is titles/effects pages, a persistent render queue, audio
  meters with a real tap, and L4 wiring over the chosen Unix socket.
