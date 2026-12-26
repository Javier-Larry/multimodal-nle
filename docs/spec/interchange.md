# Interchange — OTIO and subtitle export

Status: implemented. `packages/Interchange` depends only on `TimelineCore` for
the library; the `nle-interchange` CLI also uses `RenderPipeline` to read and
write `.mnle` documents. No third-party dependency is added.

## OTIO export

`OTIOExporter.export(project:sequenceID:assetPaths:assetDurations:)` writes one
sequence as an OpenTimelineIO `Timeline.1` JSON document.

| L1 | OTIO |
|---|---|
| `Sequence` | `Timeline.1` + root `Stack.1` |
| `Track` | `Track.1` (`kind` Video/Audio) |
| positive gap | `Gap.1` |
| video/image `Clip` | `Clip.2` + `ExternalReference.1` |
| text `Clip` | `Clip.2` + `GeneratorReference.1` (`generator_kind: mnle.text`) |
| nested sequence `Clip` | `Stack.1` item with `source_range` window |
| speed | `LinearTimeWarp.1` with `time_scalar = speed` |
| `Marker` | `Marker.2` (`BLUE`/`GREEN`/`ORANGE`/`RED`/`PURPLE`) |
| `RationalTime` | `RationalTime.1` with exact `value = num`, `rate = den` |

Lossless escape hatch: every clip embeds its full L1 JSON in
`metadata.mnle.clip`; the timeline embeds project/sequence frame rates,
sequence ID, and project sequence order; tracks embed their ID, original index,
and mute/hide/lock flags. Importing our own `.otio` therefore reconstructs the
exact `Project`, including grades, LUTs, chroma keys, secondary grades, masks,
transform keyframes, audio automation, transitions, and text.

Video tracks are written reversed (OTIO stacks composite later children on top)
and restored from `trackIndex`. Transitions are exported through metadata only;
they are not emitted as OTIO `Transition` items because OTIO transitions consume
overlap from adjacent clips, which our model does not represent.

Refused rather than rounded: rational components at or above 2^53 (precision
loss) and missing sequences (`sequenceNotFound`).

## OTIO import

`OTIOImporter.decode(_:)` accepts a `Timeline.1` or a `SerializableCollection.1`
containing a timeline. Embedded `metadata.mnle.clip` clips round-trip exactly.
Foreign timelines are read structurally:

- `Gap.1`, `Clip.1`/`Clip.2` (`media_reference` and `media_references`),
  external references, image extensions, generator text, and nested stacks.
- `LinearTimeWarp.1` becomes a rational `ClipSpeed` clamped to 1/10000.
- Markers map by color name; unknown colors become orange.
- Unsupported items/effects are skipped and reported in `warnings`.

External references with `target_url` are returned in `assetPaths` keyed by the
generated `AssetID`; missing references keep an empty path.

## Subtitles

`SubtitleExporter.srt` / `.vtt` turns text clips into subtitle entries using
their destination ranges, sorted by start time. Non-text clips are ignored.

## CLI

```bash
nle-interchange export --project in.mnle --output out.otio [--sequence <name|id>]
nle-interchange import --input in.otio --output out.mnle
nle-interchange srt --project in.mnle --output out.srt [--sequence <name|id>]
nle-interchange vtt --project in.mnle --output out.vtt [--sequence <name|id>]
```

## Verified

- Round-trip: rich project (multi-track, gaps, 2x speed, transition, animation,
  audio automation, chroma key, secondary grade, text, nested sequence, markers,
  track flags) exports and imports back equal, including asset paths.
- Foreign timeline with legacy `Clip.1`, `Clip.2`, `ExternalReference`,
  half-speed `LinearTimeWarp`, gap, image reference, and `Marker.2`.
- Malformed JSON and unsupported top-level schemas throw typed `OTIOError`.
- SRT/VTT formatting, ordering, multi-line text, hour timestamps.
