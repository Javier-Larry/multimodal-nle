# ADR 0014 — Unix socket IPC and repo-local sidecars for v0

Status: accepted
Date: 2026-12-10

## Context

The constitution left L3/L4 IPC (localhost HTTP vs Unix socket) and Python
sidecar distribution open. The tool layer is complete, so the next integration
step needs a concrete transport.

## Decision

- L3/L4 communicate over a **Unix domain socket**, not a TCP port.
- The protocol is JSON over HTTP/1.1 framing on that socket, so MCP clients and
  the Python sidecar keep standard request/response semantics without exposing
  a network listener.
- A per-launch token is still required in the handshake; the socket file lives
  in the app's support directory with user-only permissions.
- For v0 the Python sidecars run from the repository's Python 3.12 + uv
  environment. Bundling a Python framework, signing, notarization, and sandbox
  profiles are deferred until the feature set is closed.
- No shell/exec tool is exposed over the socket. Frames never cross it; only
  paths, metadata, embeddings, and structured instructions do.

## Consequences

- There is no listening TCP port to defend or firewall.
- Swift needs a small Unix-socket HTTP client; this is contained in the service
  client layer and does not leak into L1/L2.
- Debugging uses the socket path directly (`curl --unix-socket`).
- Distribution work remains a later packaging milestone, with the repo-local
  environment as the supported development path.
