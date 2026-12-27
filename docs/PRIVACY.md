# Privacy and network use

This preview is built around a cloud model. It does not work without internet
access and a DeepSeek API key. This page describes what leaves your machine.

## What is sent to DeepSeek

Requests go to the official DeepSeek API base URL (`https://api.deepseek.com/v1`)
using the key you entered. The app has no "offline AI" mode. Depending on the
action you take, the following data can be included in a request:

- your theme, instruction, or template settings;
- the media catalogue: asset names, durations, labels, scene times and
  transcript text (never the original video or audio bytes);
- the current timeline summary and the messages/tool calls exchanged with the
  agent;
- up to a small number of storyboard/draft frames (PNG/JPEG) when the
  "发送 storyboard 抽帧" toggle is on and a visual step runs;
- the search query for Agent web search, and search results that the agent
  feeds back into its reasoning;
- for 主题成片, the theme prompt, the local visual media catalogue (labels,
  durations) and optional storyboard frames when the include-frames toggle is
  on; captions and shot choices come back from DeepSeek.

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
- The user-facing agent sidecar runs locally over a Unix-domain socket
  (`tools/.cache/run/agent.sock`, mode 0600); it does not listen on TCP.

## Local processing and downloads

- The optional semantic sidecar runs locally (Whisper small transcription,
  shot detection, Chinese-CLIP retrieval) and reads the media files you open.
- Its Python environment is installed with `uv` from lockfiles. First use
  downloads packages; local semantic analysis also downloads model weights.
  These downloads contact package/model hosts and are subject to their own
  policies.
- Timeline editing, compositing and export run locally with AVFoundation and
  Metal.
- 主题成片 does not search for or download stock footage or music. It only
  reads visuals already imported by the user and, if chosen, the music track
  selected in the dock; the only network step is the DeepSeek plan/caption
  request.
- The app sends no analytics to the project author.

## What this preview does not do

- It does not upload original full-resolution media files to DeepSeek; only
  metadata, transcripts and sampled frames as described above.
- It does not provide other cloud providers in the app. The other provider
  adapters present in the code are unverified and hidden.
- It does not include a bundled runtime or signed app; see the README.
