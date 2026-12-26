#!/bin/sh
# Source from the repo root: source tools/env.sh
# Keeps downloaded tools, Python installs and caches inside this repository.

ROOT="$(pwd)"
if [ ! -f "$ROOT/AGENTS.md" ] || [ ! -d "$ROOT/tools" ]; then
  echo "tools/env.sh: run from the repo root (source tools/env.sh)" >&2
  return 1 2>/dev/null || exit 1
fi

export REPO_ROOT="$ROOT"
# A fresh clone has no repo-local toolchain. In that case keep the caller's
# PATH so a normal Xcode / uv / xcodegen / swiftlint installation works.
if [ -d "$ROOT/tools/.toolchain" ]; then
  export PATH="$ROOT/tools/bin:$ROOT/tools/.toolchain/uv:$ROOT/tools/.toolchain/xcodegen:$PATH"
fi

# uv: never modify shell profiles, never fall back to system Python.
export UV_NO_MODIFY_PATH=1
export UV_CACHE_DIR="$ROOT/tools/.cache/uv"
export UV_PYTHON_INSTALL_DIR="$ROOT/tools/.toolchain/python"
export UV_PYTHON_BIN_DIR="$ROOT/tools/bin"
export UV_PYTHON_PREFERENCE=only-managed
export UV_PYTHON_DOWNLOADS=automatic
export UV_PYTHON_INSTALL_MIRROR="${UV_PYTHON_INSTALL_MIRROR:-https://mirrors.ustc.edu.cn/github-release/astral-sh/python-build-standalone}"
export UV_DEFAULT_INDEX="${UV_DEFAULT_INDEX:-https://pypi.tuna.tsinghua.edu.cn/simple}"
export PIP_INDEX_URL="${PIP_INDEX_URL:-https://pypi.tuna.tsinghua.edu.cn/simple}"

# Python / pip caches.
export PIP_CACHE_DIR="$ROOT/tools/.cache/pip"
export PIP_REQUIRE_VIRTUALENV=true
export PYTHONPYCACHEPREFIX="$ROOT/tools/.cache/pycache"

# Model caches: Hugging Face / PyTorch weights stay inside the repository.
export HF_HOME="$ROOT/tools/.cache/huggingface"
export HF_HUB_CACHE="$HF_HOME/hub"
export TORCH_HOME="$ROOT/tools/.cache/torch"
export HF_HUB_DISABLE_TELEMETRY=1
# huggingface.co is unreachable from this network; the mirror serves the same
# files. Override with HF_ENDPOINT if a direct connection works.
export HF_ENDPOINT="${HF_ENDPOINT:-https://hf-mirror.com}"

# Tool caches.
export XDG_CACHE_HOME="$ROOT/tools/.cache/xdg"
export XDG_DATA_HOME="$ROOT/tools/.share"
export XDG_CONFIG_HOME="$ROOT/tools/.config"
export RUFF_CACHE_DIR="$ROOT/tools/.cache/ruff"
export MYPY_CACHE_DIR="$ROOT/tools/.cache/mypy"
export CLANG_MODULE_CACHE_PATH="$ROOT/tools/.cache/clang"
export SWIFT_MODULE_CACHE_PATH="$ROOT/tools/.cache/swift"

# SwiftPM locations used by tools/swift wrapper.
export SWIFTPM_CACHE_DIR="$ROOT/tools/.cache/swiftpm"
export SWIFTPM_CONFIG_DIR="$ROOT/tools/.config/swiftpm"
export SWIFTPM_SECURITY_DIR="$ROOT/tools/.config/swiftpm/security"
