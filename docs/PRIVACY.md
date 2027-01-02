# Privacy and network use

This preview is built around a cloud model. It does not work without internet
access and a DeepSeek API key. This page describes what leaves your machine.

## What is sent to DeepSeek

Requests go to the official DeepSeek API base URL (`https://api.deepseek.com/v1`)
using the key you entered. The app has no "offline AI" mode. Depending on the
action you take, the following data can be included in a request:

- your instruction or follow-up messages in the AI conversation;
- the media catalogue: asset names, durations, labels, scene times, semantic
  scene labels and transcript text (never the original video or audio bytes);
- the current timeline (clips, tracks, text, effects and their parameters) and
  the messages/tool calls/tool results exchanged with the agent;
- the search query for Agent web search, and search results that the agent
  feeds back into its reasoning — only when you turn on network tools and
  approve that individual call;
- for a `terminal` download, the URL you approved, and the downloaded file's
  name/size reported back to the agent. The file itself is not uploaded.

A verification press sends one minimal request (a one-token reply) and may
incur a small charge. No request is sent before you press **验证并连接** and
later press a generate/send button.

DeepSeek's handling of that data is governed by DeepSeek's terms and privacy
policy. This project does not control it.

## Key handling

- The API key is stored in macOS Keychain, account `deepseek`.
- It is read only for a request and sent in the Authorization header to
  DeepSeek. It is not written into projects, prompts, changelogs, or the repo.
- **断开并删除 key** deletes the Keychain item and disables cloud calls.
- The AI page runs the bundled DeepSeek Harness web runtime as a local child
  process. It receives the DeepSeek key from Keychain through the
  `DEEPSEEK_API_KEY` environment variable for that process only and uses it to
  call DeepSeek; the key is not written to project files. The Harness web
  server listens on a loopback-only `127.0.0.1` port with a per-run token and
  is rendered inside an in-app `WKWebView` with a non-persistent website data
  store. Its state lives under
  `~/Library/Application Support/MultimodalNLE/DSH`.
- Timeline tools are exposed to Harness through the bundled `nle-mcp` stdio
  helper, which talks to the app only over a private Unix socket
  (`/tmp/multimodal-nle-tools-<uid>.sock`, mode 0600). No TCP port is opened for
  tool access.
- The older Swarm candidate runtime's local history stored up to 20 project
  snapshots in macOS `UserDefaults`; it is not used by the embedded Harness AI
  page and is never synced or uploaded. Key verification and web search still
  use the local Python agent sidecar over `tools/.cache/run/agent.sock` (mode
  0600).

## Local processing and downloads

- The optional semantic sidecar runs locally (Whisper small transcription,
  shot detection, Chinese-CLIP retrieval) and reads the media files you open.
- Its Python environment is installed with `uv` from lockfiles. First use
  downloads packages; local semantic analysis also downloads model weights.
  These downloads contact package/model hosts and are subject to their own
  policies.
- Timeline editing, compositing and export run locally with AVFoundation and
  Metal.
- The agent never searches for or downloads stock footage or music on its own.
  Download and web search are off unless you turn network tools on, and each
  call needs one-time approval. `terminal` only accepts `curl`/`wget`-style
  download commands into the project folder sandbox.
- The app sends no analytics to the project author.

## What this preview does not do

- It does not upload original full-resolution media files to DeepSeek; only
  metadata, transcripts and sampled frames as described above.
- It does not provide other cloud providers in the app. The other provider
  adapters present in the code are unverified and hidden.
- The published source archive does not ship a signed or notarised app; the
  local `tools/package-app.sh` bundle embeds Node and DeepSeek Harness but not
  the Python sidecars. See the README.
