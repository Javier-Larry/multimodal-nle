# Agent sidecar (L4)

Cloud planning for the auto-edit loop, with the user's own key.

- **Providers**: OpenAI, Anthropic, DeepSeek, Google Gemini, and any custom
  OpenAI-compatible base URL. Model/base URL are user-editable presets.
- **Key safety**: keys arrive per `plan` request (the app reads Keychain); the
  sidecar holds them in memory only and never writes them to disk or logs.
- **Vision**: the sidecar reads media paths itself, extracts up to 12 storyboard
  frames with PyAV, and sends them inline to vision-capable models. Frames never
  cross the socket.
- **Plan contract**: strict JSON (assets, source-in seconds, durations, optional
  music); ids/bounds/total duration are validated, one corrective retry, then a
  structured `invalid_plan`.
- **Transport**: Unix-domain socket JSON lines at
  `tools/.cache/run/agent.sock`, started on demand by `AgentSidecar` or the app.

Contract: `docs/spec/agent-sidecar.md`; decisions: ADR 0019.

```bash
source tools/env.sh
cd services/agent
uv run ruff check . && uv run mypy --strict . && uv run pytest
uv run python -m agent_service --socket ../.cache/run/agent.sock
```

`nle-agent` in `packages/AutoEdit` exercises the same path; the local provider
needs no key. The tool-loop/MCP server is still not wired.
