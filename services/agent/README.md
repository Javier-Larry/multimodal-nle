# Python sidecar: agent layer (v0 scaffold)

This service is intentionally empty of LLM/tool-loop code in the scaffold.

v0 scope:

- Host the MCP server on `127.0.0.1` with a per-launch bearer token.
- Expose one atomic tool: `trim_clip`.
- Validate every tool call against `docs/spec/agent-tools.yaml` and timeline invariants.
- No shell/exec tool. No direct pixel or file mutation.

See `docs/spec/agent-tools.yaml`.
