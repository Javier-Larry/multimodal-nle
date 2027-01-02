# Agent sidecar (L4) — spec

Status: P3 planner, the instruction tool-loop agent, and the A–D review
council implemented. A local planner and a cloud planner both feed the same
deterministic compiler. The instruction agent runs a bounded tool loop on an
existing sequence; the sidecar is only an LLM gateway and validator, never the
editor. The cloud path uses the user's own API key, entered in the app and
stored in Keychain. The key is sent per request to the sidecar and is never
written to disk, logs, or the project. Remote providers (and non-loopback
Ollama endpoints) require the persisted explicit `cloudEnabled` consent toggle
in the app; local/loopback paths and the deterministic local critic/council run
without any network call.

**Preview scope (2026-12-26).** The macOS app exposes DeepSeek only. Its
settings sheet no longer offers a provider/model/base-URL picker: one verified
DeepSeek connection (`check`) sets `cloudEnabled` and is the user's consent to
send requests. The other presets below remain in this sidecar and the CLI for
experiments; they are not validated or exposed in the app.

## Provider presets

| Preset | Default base URL | Default model | Notes |
|---|---|---|---|
| 本地（无需 key） | — | Chinese-CLIP | theme → scene retrieval, no network |
| OpenAI | `https://api.openai.com/v1` | `gpt-4.1` | OpenAI-compatible chat |
| Anthropic | `https://api.anthropic.com/v1` | `claude-sonnet-4-5` | messages API |
| DeepSeek | `https://api.deepseek.com/v1` | `deepseek-chat` | OpenAI-compatible |
| Google Gemini | `https://generativelanguage.googleapis.com/v1beta` | `gemini-2.5-flash` | generateContent |
| Ollama | `http://localhost:11434/v1` | `llama3.2` | loopback by default, empty key allowed, no auto-download |
| 自定义兼容端点 | user supplied | user supplied | any OpenAI-compatible base URL |

For CLI/experimental use, model and base URL can be supplied per request. The
app's settings sheet stores only the DeepSeek include-images toggle and the
successful connection flag in UserDefaults; the DeepSeek key is in Keychain.
**断开并删除 key** deletes the Keychain item and disables cloud calls. Before
a successful `check`, AI actions are rejected before the sidecar starts.

DeepSeek image-bearing `plan` and `critique` requests are routed to
`deepseek-flash` when the configured model is `deepseek-chat`; text and tool
turns keep `deepseek-chat`. The result's `model` field records the model that
was actually used.

## Socket protocol

Newline-delimited JSON over `tools/.cache/run/agent.sock` (mode 0600). The app
and `nle-agent` start the sidecar on demand and shut it down at the end. No TCP
listener, no shell/exec method.

| Method | Params | Result |
|---|---|---|
| `ping` | — | `{version}` |
| `status` | — | `{version, providers[]}` |
| `check` | `provider` | `{model}` — one minimal request to verify the key/model; returns the provider error code on rejection |
| `plan` | `provider`, `brief`, `media`, `max_storyboard_frames` | `{plan, provider, model, storyboard_frames}` |
| `turn` | `provider`, `messages[]`, `tools[]`, `temperature`, `max_output_tokens`, `stream` | `{message, usage, provider, model, finish_reason}` |
| `critique` | `provider`, `rubric`, `frames[{path,label}]` | `{verdict, score, issues[], suggestions[], usage}` |
| `council` | `provider`, `task`, `media[{asset_id,duration_seconds,label}]`, `target_duration_seconds`, `music_asset_id?`, `perspectives[{id,focus,instruction}]` (2...5) | `{proposals[{perspective, plan, rationale, self_score?}], peer_reviews[{reviewer, ranking[], critique}], rejected_proposals, usage}` |
| `web_search` | `api_key`, `query`, optional `count` (1...10, default 5), `need_content`, `ori_question?`, `base_url?` | `{query, results[{title, url, snippet, summary, content, site_name, site_icon, date, authority, rerank_score}]}` |
| `shutdown` | — | `{}` |

`provider` is `{kind, model, api_key, base_url?, include_images}`. The API key
is required for cloud kinds (OpenAI/Anthropic/DeepSeek/Gemini/custom) and is
held only for the request; `ollama` accepts an empty key.

`turn` is the edit-agent call: the Swift side owns the system prompt, the
29-tool pure catalog plus 13 media tools and the enabled host tools
(`terminal`, `web_search`; schema v7+), 12 App-local capability tools (57 total), and the transcript. The sidecar translates the provider wire
format and returns the assistant message (text plus zero or more tool calls)
with token usage. Tools are passed as JSON Schema, not executed here.

`web_search` calls DeepSeek Search API `POST <base_url or
https://api.deepseek.com/v1>/tools/search` with `Authorization: Bearer <key>`.
The key is a `SecretStr` in the per-request DTO and is never persisted or
logged. Query/count/need_content/optional ori_question are forwarded; results
are schema-validated (`invalid_response` on malformed payloads), API/network
errors map to structured `http_error`/`network_error`, and optional page
content is truncated to 4000 characters per result. The endpoint is read-only;
search results are untrusted data in the agent prompt.

`council` is a narrow blind-review call: no tools are available and proposals
are plan payloads only. Each perspective returns a validated plan; invalid
JSON/plans are dropped and counted in `rejected_proposals`; peers see
anonymized A/B/… labels with self-reported scores removed, so scores and peer
rankings never enter the deterministic judgment on the Swift side; leaving no
usable proposals returns an empty result so Swift falls back to local critics.

`stream: true` switches the response to newline-delimited events on the same
socket: zero or more `{"event":"text_delta","text":"…"}` followed by exactly one
terminal `{"event":"done","result":TurnResult}` or
`{"event":"error","error":{code,message}}`. OpenAI-compatible endpoints use real
SSE. Anthropic and Gemini emit their text as one delta before the terminal
event; this is a documented limitation, not a fake stream.

`critique` takes JPEG **paths** (never pixels) so the sidecar can attach frames
to a vision-capable provider. Paths must be regular files, at most 20 MB each
and 12 frames; the response is schema-validated with one corrective retry.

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

## Instruction agent

`nle-agent --instruction` and the App's 剪辑指令 mode edit an existing sequence
through the same 30 pure tools plus the media-tool layer, the restricted
host tools and the 12 App-local capability tools (57 tools total; schema v8). The loop lives in Swift (`AutoEdit.EditAgent`):

1. Build a prompt from the sequence digest, per-asset perception (duration,
   speech lines, pauses, scene boundaries, words-per-minute, technical flags),
   and a cue sheet (`assets a*`, tracks `v*`/`au*`, clips `c*`, shots `s*`,
   `seq`). Media facts are untrusted data.
2. Ask the model for one JSON turn. Canonical tool arguments are the only
   accepted form; `{"cue":"s2"}` and asset aliases are expanded by the cue
   resolver before decoding. An unknown cue is `invalid_argument`.
3. Apply all calls in one atomic `ToolPlan` with `expected_timeline_version`.
   A failed plan rolls back; the loop retries at most twice with the structured
   error appended, then stops with a reason.
4. After the tool turn, run one bounded deterministic self-review
   (`maxReviewRounds`, default 1) that can append a corrective turn. The
   transcript is multi-turn, so "make it tighter" can build on the previous
   edit.
5. Rank candidates with `EditScore.rank` (technical pass, pacing/beat fit,
   penalty per finding). `--candidates 1...3` re-runs the same request from the
   same base project; nothing is compared across different base states.

The model never receives an undo stack or a mutable project. The CLI writes an
MP4, the edited `.mnle`, and a trace JSON with every candidate, tool call,
finding, usage, optional review, and the export probe. The App applies a
candidate by replacing the current sequence and pushing one undo snapshot.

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

# local Ollama (loopback, no key by default)
swift run --package-path packages/AutoEdit nle-agent \
  --provider ollama --model llama3.2 \
  --assets a.mov,b.mov --duration 15 --output ollama.mp4

# web_search uses a DeepSeek key from DEEPSEEK_API_KEY (or --search-api-key-env);
# instruction-mode terminal downloads are sandboxed to the input project folder.
DEEPSEEK_API_KEY=… NLE_LLM_API_KEY=… swift run --package-path packages/AutoEdit nle-agent \
  --provider deepseek --model deepseek-chat \
  --instruction "搜索夜跑参考并把需要的信息整理出来" \
  --input tools/.cache/p1-demo.mnle

# edit an existing project from an instruction; --input is the source .mnle,
# --project is the edited output. Deltas stream to stdout.
NLE_LLM_API_KEY=… swift run --package-path packages/AutoEdit nle-agent \
  --provider deepseek --model deepseek-chat \
  --instruction "删掉第二个镜头，让开场更紧凑" \
  --input tools/.cache/p1-demo.mnle \
  --candidates 2 --review-frames 4 \
  --output tools/.cache/agent-demo.mp4 \
  --project tools/.cache/agent-demo.mnle \
  --report tools/.cache/agent-demo-trace.json
```

Planner mode writes `.mnle`, MP4, and a JSON report (provider, model,
storyboard frame count, plan, score, gates, export probe). Instruction mode
writes the edited `.mnle`, MP4, and a trace JSON (instruction, every candidate
with rank/tokens/tools/findings, usage, optional vision review, export probe,
pass/fail).

## App

- AI page has three modes: 模板, 自由主题, 剪辑指令.
- 剪辑指令 uses the same provider/key settings as the cloud planner. It streams
  the assistant text into a bubble, shows a step log, findings, and token counts.
- Candidate count 1/2/3; candidates are sorted by deterministic rank. Nothing
  changes until 应用 is pressed, and apply replaces the current sequence in one
  undo step. Other sequences are not copied over.
- 视觉复审 is explicit: it samples up to 4 shot-midpoint frames, sends their
  paths through `critique`, and shows the verdict/issues/suggestions. It needs a
  key and spends tokens, so it never runs silently.
- No fake replies: errors from the provider, validation, tools, or gates are
  shown verbatim and nothing is applied without the button.

## Limits

- Planner mode returns one candidate; instruction mode is capped at 3. The cap
  is deliberate: each candidate is a full tool-loop run and costs tokens.
- Streaming is true SSE only for OpenAI-compatible endpoints. Anthropic and
  Gemini return their text in one delta; the terminal event is always explicit.
- The cue sheet is rebuilt per run; cue names are not stable across edits that
  reorder or delete clips. The model sees the fresh sheet each turn.
- `include_images` is all-or-nothing in planner mode; critique frames are
  selected deterministically by shot midpoint.
- Tool schema is v8 (30 pure + 13 media + 2 host + 12 App-local = 57): the agent edits
  existing sequences but cannot create sequences or place nested clips. Those
  tools need explicit approval. `analyze_music_structure` is read-only;
  `terminal` only parses curl/wget downloads into the project sandbox and
  `web_search` calls DeepSeek Search API, both only with explicit consent.
- Review is bounded: one structural self-review round and at most 8 model turns.
  A run that hits the cap reports `didReachLimit` instead of pretending success.
- Council fallback is deterministic: any sidecar/provider/validation failure
  leaves the local critic report intact rather than failing the edit.
- The key lives in Keychain for the logged-in user; app sandboxing/packaging is
  not configured for distribution yet.
