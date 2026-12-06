# ADR 0001 — Repo-local toolchain

Status: accepted
Date: 2026-12-06

## Context

The project must be easy to remove without leaving downloaded development tools
behind. Homebrew is not installed, and installing it would modify global
directories.

## Decision

- Downloaded tools live under `tools/.toolchain/`.
- Caches and build output live under `tools/.cache/`.
- `tools/env.sh` prepends `tools/bin` to `PATH` and redirects uv, pip, ruff,
  mypy, SwiftPM, and Xcode build caches into the repo.
- No Homebrew, no `~/.local`, no shell-profile edits.
- Xcode itself is a system prerequisite; it is not vendored.

## Consequences

- Every shell needs `source tools/env.sh` (or use `tools/bin/...` explicitly).
- CI must install or cache the same tools.
- Deleting the repo deletes the toolchain, caches, Python installs, and backups.

The system Python replacement in ADR 0003 is an explicit exception to the
"everything inside the repo" rule.
