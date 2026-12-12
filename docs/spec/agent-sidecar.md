# Agent sidecar (L4) — spec

Status: P3 implemented. A local planner and a cloud planner both feed the same
deterministic compiler. The cloud path uses the user's own API key, entered in
the app and stored in Keychain. The key is sent per request to the sidecar and
is never written to disk, logs, or the project.

## Provider presets

| Preset | Default base URL | Default model | Notes |
|---|---|---|---|
| 本地（无需 key） | — | Chinese-CLIP | theme → scene retrieval, no network |
| OpenAI | `https://api.openai.com/v1` | `gpt-4.1` | OpenAI-compatible chat |
| Anthropic | `https://api.anthropic.com/v1` | `claude-sonnet-4-5` | messages API |
| DeepSeek | `https://api.deepseek.com/v1` | `deepseek-chat` | OpenAI-compatible |
| Google Gemini | `https://generativelanguage.googleapis.com/v1beta` | `gemini-2.5-flash` | generateContent |
| 自定义兼容端点 | user supplied | user supplied | any OpenAI-compatible base URL |

Model and base URL are editable; the presets only fill defaults. The in-app
settings sheet stores the provider/model/base URL/include-images toggle in
`UserDefaults` and the key per provider in Keychain (`com.multimodalnle.llm`).
Clearing a key deletes the Keychain item.

## Socket protocol

Newline-delimited JSON over `tools/.cache/run/agent.sock` (mode 0600). The app
and `nle-agent` start the sidecar on demand and shut it down at the end. No TCP
listener, no shell/exec method.

| Method | Params | Result |
|---|---|---|
| `ping` | — | `{version}` |
| `status` | — | `{version, providers[]}` |
| `plan` | `provider`, `brief`, `media`, `max_storyboard_frames` | `{plan, provider, model, storyboard_frames}` |
| `shutdown` | — | `{}` |

`provider` is `{kind, model, api_key, base_url?, include_images}`. The API key
is required for cloud kinds and is held only for the request.

```json
{
  "method": "plan",
  "provider": {"kind": "deepseek", "model": "deepseek-chat", "api_key": "…"},
  "brief": {
    "title": "产品预告", "style": "cinematic", "pacing": "moderate",
    "target_duration_seconds": 15, "platform": "horizontal16x9"
  },
  "media": [
    {"asset_id": "…", "path": "/abs/a.mov", "duration_seconds": 10,
     "label": "海边", "transcript": null, "scene_times": [1.2, 4.8]}
  ],
  "max_storyboard_frames": 6
}
```

## Storyboard

The sidecar reads each media file itself; frames never cross the socket. For
the first `max_storyboard_frames` (≤12), it seeks to a scene midpoint (or
20/50/80 % when no scenes are supplied), decodes one PyAV frame, shrinks it to
512 px, JPEG-encodes it, and attaches it as base64 to the provider request. The
prompt lists the image order. `include_images: false` or 0 frames sends a
text-only request (use it for text-only models).

## Plan contract

The model must return exactly one JSON object:

```json
{
  "title": "cut",
  "music_asset_id": null,
  "shots": [
    {"asset_id": "…", "source_in_seconds": 0, "duration_seconds": 1.5}
  ]
}
```

Validation before anything touches the timeline:

- every `asset_id` exists in the supplied catalog;
- `source_in_seconds + duration_seconds` fits the asset;
- every shot is ≥0.1 s;
- shot durations sum to the brief target within 0.1 s;
- `music_asset_id` is null or in the catalog.

Fenced JSON or surrounding prose is stripped once. An invalid answer gets one
retry with the validation error appended to the prompt; a second failure returns
`invalid_plan`. The Swift `LLMPlanCompiler` converts seconds to `RationalTime`,
re-checks source bounds, and builds the `EditPlan`; `EditPlanCompiler` then
validates every clip. No auto-correction of bad plans beyond rational rounding
of the final shot to the target.

The sidecar prompt marks transcripts, labels, file names, and image content as
untrusted data and forbids following instructions found inside them.

## Local planner

`ThemeMontagePlanner` (AutoEdit) needs no key: it queries the semantic index with
the theme sentence, keeps scenes long enough for the paced shot length (style ×
pacing target mean), cycles them in score order, and lays them out evenly with
the final shot absorbing rational rounding. Music is optional. It scores with
pacing fit and a technical gate only; beat alignment requires a beat grid.

## CLI

```bash
# local (no key, starts the semantic sidecar)
swift run --package-path packages/AutoEdit nle-agent \
  --provider local --theme "蓝色 冷静 科技感" \
  --assets tools/.cache/p1-media/p1-shot-1.mov,tools/.cache/p1-media/p1-shot-2.mov \
  --music tools/.cache/p1-media/p1-music.wav --duration 15 \
  --output tools/.cache/p3-demo.mp4 \
  --project tools/.cache/p3-demo.mnle \
  --report tools/.cache/p3-demo-report.json

# cloud: key comes from an environment variable, never an argument
NLE_LLM_API_KEY=… swift run --package-path packages/AutoEdit nle-agent \
  --provider deepseek --model deepseek-chat --storyboard-frames 6 \
  --assets a.mov,b.mov --duration 15 --output cloud.mp4
```

The CLI writes the same three artifacts as P1/P2: `.mnle`, MP4, JSON report
(provider, model, storyboard frame count, plan, score, gates, export probe).

## App

- AI toolbar → assistant panel. Provider picker, theme, style/pacing, duration,
  generate, candidate summary, apply.
- Gear → provider presets, model, base URL, include-images toggle, Keychain key
  save/clear.
- Local mode works with no key. Cloud mode is disabled until a key is stored.
- Apply adds the generated sequence to the current project as one undo step and
  switches to it; the old timeline is untouched.
- No fake replies: errors from the provider, validation, or gates are shown
  verbatim and nothing is applied without the button.

## Limits

- The planner returns one candidate, not a search set. Regenerate manually.
- No streaming; the request blocks up to 180 s. The CLI/UI show a stage label.
- No tool loop: the LLM emits a plan only. Applying it to an existing timeline
  still needs `create_sequence`/nested tools, which are deferred.
- `include_images` is all-or-nothing; per-shot images are not selected.
- Token budgets are not tracked; reports contain no usage numbers yet.
- The key lives in Keychain for the logged-in user; app sandboxing/packaging is
  not configured for distribution yet.
