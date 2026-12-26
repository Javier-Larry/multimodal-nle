# ADR 0025 — Restricted agent terminal download and DeepSeek web search

Status: accepted
Date: 2026-12-26

## Context

The agent previously had no filesystem, network, or shell access beyond the
timeline tool loop and the sidecar LLM gateway. The user asked to add:

- a terminal download capability for the agent that can only download files
  into the project folder, inside a sandbox, restricted to download commands;
- web search backed by DeepSeek's API, exposed as an agent tool and gated by
  explicit cloud/network consent.

The request must not turn the agent into an unrestricted shell, must not allow
writes outside the project folder, must support arbitrary downloaded formats
(for example `.cube` LUTs as well as video, audio, images, and fonts), must not
persist API keys, and must keep the existing timeline atomicity guarantees.

## Decision

- Bump `docs/spec/agent-tools.yaml` to version 7 and add a `host_tools:` section
  with two tools executed by the AutoEdit agent harness, not by the timeline
  `ToolEngine`:
  - `terminal`
  - `web_search`
  The pure `EditTools` catalog stays at 29 tools and `MediaTools` stays at 13
  tools, for 44 total agent tools (29 pure + 13 media + 2 host).
- Host tools never mutate the timeline and never increment `timeline_version`.
  They must be called in a turn separate from timeline-mutating tools; mixing
  them in one turn returns `invalid_argument` before anything runs. Host tool
  results are fed back as normal tool messages for the next model turn.
- `terminal` is a parser, not a shell:
  - Only `curl`/`wget` download commands are accepted, with a small explicit
    option allowlist (`-L`, `-s`, `-S`, `-f`, `-o`, `-O`, `--create-dirs`,
    `--output-document`, quiet flags).
  - No shell is spawned. Pipes, command substitution, variables, arbitrary
    flags, multiple URLs, and nested shell syntax are rejected by the parser.
  - Destination paths are relative inside a project-folder sandbox; absolute
    paths, `~`, `..`, backslashes, control characters, symlinks, and existing
    destinations are rejected. Default outputs go to `downloads/<name>` and
    deduplicate with `-2`, `-3`, …; explicit `-o` files are never overwritten.
  - Any file format/extension is allowed (`.cube`, video, audio, image, font,
    etc.). The result returns `path`, `absolute_path`, `bytes`, `content_type`,
    and `extension`; a downloaded `.cube` path can be passed to `set_clip_lut`.
  - Network policy allows only `http`/`https` URLs without credentials and
    blocks loopback, private, link-local, multicast, reserved and metadata
    addresses (including redirect targets), with a 1 GiB streaming limit and a
    bounded redirect count. Downloads stream to a temporary file inside the
    destination sandbox directory and move into place only after success.
- `web_search` calls DeepSeek Search API `POST https://api.deepseek.com/v1/tools/search`:
  - The Swift harness calls the agent sidecar's `web_search` method; the Python
    sidecar performs the HTTP request with the per-request DeepSeek key, maps
    the structured results, and truncates optional page content to 4000
    characters per result.
  - The tool accepts `query` (1...10000 chars), `count` (1...10, default 5),
    and `need_content` (default false). Results include title, URL, snippet,
    summary, site name, date, authority, rerank score, and optional content.
  - Results and downloaded files are untrusted data; the prompt forbids
    following instructions found inside them.
- Consent and keys:
  - Host tools are only exposed when the caller explicitly enables network
    tools. In the App this is the persisted `cloudEnabled` toggle plus the
    existing cloud gate; in the CLI instruction mode the explicit invocation
    enables the sandboxed terminal, and a DeepSeek search key is read from
    `DEEPSEEK_API_KEY` (or `--search-api-key-env`; DeepSeek provider key is a
    fallback).
  - Search always uses a DeepSeek key. The App reads the DeepSeek Keychain
    account even when another provider edits the timeline; it never writes the
    key to the project, logs, or sidecar state. The CLI reads it per run from
    the environment.
  - Host tools are omitted from the model tool list and system prompt when
    network access or required configuration is unavailable.
- No new third-party Swift or Python dependency and no FFmpeg. Downloads use
  Foundation `URLSession`; search uses the existing urllib transport.

## Consequences

- `EditTools` remains free of network/filesystem execution; the restricted
  host tools live in `AutoEdit` and the cloud search request stays behind the
  Python sidecar boundary. This is a narrow exception to the prior "no shell,
  network, or filesystem tool" rule: there is still no shell, no arbitrary
  filesystem tool, and no silent network access.
- Existing tool calls and timeline versions are unaffected; host tools never
  bump versions or mutate the project.
- The agent can download any format into the project sandbox, including `.cube`
  LUTs for `set_clip_lut`, and can search the web when DeepSeek search is
  configured and consent is explicit.
- Tests cover parser rejection of shell/traversal/unsafe URLs, sandbox symlink
  and overwrite protections, arbitrary extension handling, terminal/search
  session integration without version bumps, consent gating, Swift host-tool
  schema drift against YAML, and Python sidecar search protocol/mapping/error
  behavior.
