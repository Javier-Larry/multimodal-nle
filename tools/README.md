# Repo-local toolchain

Everything downloaded for development stays in this directory. There is no
Homebrew installation, no `~/.local` install, and no shell-profile edit.

## Use

From the repository root:

```bash
source tools/env.sh
```

When `tools/.toolchain/` exists, this prepends `tools/bin` to `PATH` and
redirects uv, pip, ruff, mypy, SwiftPM, and Xcode DerivedData caches into
`tools/.cache/`. A fresh clone has no toolchain: the wrappers in `tools/bin/`
then fall back to `xcodegen` / `uv` / `swiftlint` on your `PATH`. Install those
yourself (for example with Homebrew) if you do not have the repo-local copies.
`tools/bin/python3` similarly uses the managed Python when present, otherwise
the system Python.

## Contents

- `tools/bin/` — small wrappers: `xcodegen`, `swiftlint`, `uv`, `swift`,
  `python3`.
- `tools/.toolchain/xcodegen/` — XcodeGen 2.49.0.
- `tools/.toolchain/swiftlint/` — SwiftLint 0.65.1.
- `tools/.toolchain/uv/` — uv 0.13.13.
- `tools/.toolchain/python/` — uv-managed CPython 3.12.16.
- `tools/.cache/` — package caches and Xcode DerivedData.
- `tools/.backup/` — Python 3.11 framework/app backup (about 563 MB), if present.
- `tools/generate-hide-grain.py` — regenerates the original seamless leather
  grain tile used by AppUI. The output is
  `packages/AppUI/Sources/AppUI/Resources/Materials/hide-grain.png`. The script
  uses only the Python standard library; do not hand-edit the PNG.

## Cleanup

```bash
rm -rf tools/.toolchain tools/.cache tools/.backup
rm -rf MultimodalNLE.xcodeproj
```

Then regenerate the Xcode project with `xcodegen generate`.

The system Python 3.12.10 is outside this cleanup because it was installed
system-wide by ADR 0003. The backup in `tools/.backup/` is the rollback path.
