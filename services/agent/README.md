# Python sidecar: agent layer (v0 scaffold)

This service hosts the future LLM tool loop and MCP server. The tool contract
already lives in `docs/spec/agent-tools.yaml` (v4, 26 tools).

v0 scope:

- Host the MCP server on `127.0.0.1` with a per-launch bearer token.
- Validate every tool call against `docs/spec/agent-tools.yaml` and timeline
  invariants.
- Use `prompts/system.md` as the agent system prompt: tool list, invariant
  summary, plan/rollback loop, and untrusted-media rules.
- No shell/exec tool. No direct pixel or file mutation.

The prompt is checked against the schema by `tests/test_prompt.py`, so adding a
tool without updating the prompt fails CI locally.
