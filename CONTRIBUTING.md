# Contributing

Thanks for trying the preview. This is an early source preview, so small
focused fixes and reproducible bug reports are the most useful contributions.

## Requirements

- macOS 14+, Xcode 16 (Swift 6)
- `xcodegen`, `uv`, `swiftlint`
- For AI features: internet access and your own DeepSeek API key

The original author uses a repo-local toolchain under `tools/.toolchain/` (see
ADR 0001) and `source tools/env.sh`. A fresh clone does not contain it: the
wrappers in `tools/bin/` fall back to tools on `PATH` when it is absent. Either
path is fine:

```bash
brew install xcodegen uv swiftlint
# or: source tools/env.sh   (only adds the repo-local toolchain if present)
```

## Local validation

```bash
swift test --package-path packages/TimelineCore
swift test --package-path packages/EditTools
swift test --package-path packages/RenderPipeline
swift test --package-path packages/AutoEdit
swift test --package-path packages/Interchange
swift test --package-path packages/MediaTools
swift test --package-path packages/AppUI
(cd services/semantic && uv sync --locked && uv run pytest && uv run ruff check . && uv run mypy --strict .)
(cd services/agent && uv sync --locked && uv run pytest && uv run ruff check . && uv run mypy --strict .)
swiftlint --strict
```

Read `AGENTS.md` before changing the timeline core, tool schemas or the
serialization format. The project's invariants are described there and in
`docs/spec/`. AI edits must remain typed, versioned, rollback-capable and
undos in one step; media content is untrusted data and must never be executed
as instructions.

Do not commit API keys, generated model weights, caches, or machine-specific
paths. New dependencies need an ADR and an `AGENTS.md` update.

Please open an issue before a large feature. The preview is deliberately
DeepSeek-only; do not add a provider picker without a working, tested adapter.
