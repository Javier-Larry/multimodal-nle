# ADR 0003 — System Python 3.12 replacement

Status: accepted
Date: 2026-12-06

## Context

The machine had python.org Python 3.11 installed system-wide. The project
requires Python 3.12+. The user explicitly requested replacing 3.11 with 3.12
at the system level, even though this is an exception to the repo-local
toolchain rule.

## Decision

- Install the official python.org 3.12.10 macOS package system-wide.
- Back up the 3.11 framework and app under `tools/.backup/` before removal.
- Remove the 3.11 framework, app, package receipts, and stale `/usr/local/bin`
  symlinks after 3.12 is verified.
- Keep a project-local uv-managed Python 3.12.16 for sidecar reproducibility.

## Consequences

- System files now exist outside the repo; "delete repo = clean machine" is no
  longer literally true for Python.
- The backup in `tools/.backup/` is the rollback path.
- Project commands should still use `source tools/env.sh` and the repo-local
  Python so builds are reproducible.
