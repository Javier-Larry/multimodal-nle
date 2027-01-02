"""Entrypoint for the semantic sidecar."""

from __future__ import annotations

import argparse
import os
from pathlib import Path

from . import __version__
from .analysis import Analyzer
from .index import EmbeddingIndex
from .models import ChineseClipEngine, WhisperEngine
from .server import SemanticServer
from .service import SemanticService


def repo_root() -> Path:
    override = os.environ.get("REPO_ROOT")
    if override:
        return Path(override)
    return Path.cwd()


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Multimodal NLE semantic sidecar (whisper + SigLIP2)"
    )
    parser.add_argument(
        "--socket",
        type=Path,
        default=repo_root() / "tools/.cache/run/semantic.sock",
    )
    parser.add_argument(
        "--cache",
        type=Path,
        default=repo_root() / "tools/.cache/semantic",
    )
    arguments = parser.parse_args()
    socket_path = Path(arguments.socket)
    cache_dir = Path(arguments.cache)
    cache_dir.mkdir(parents=True, exist_ok=True)
    analyzer = Analyzer(
        whisper=WhisperEngine(cache_dir),
        siglip=ChineseClipEngine(cache_dir),
        cache_dir=cache_dir,
    )
    service = SemanticService(
        analyzer=analyzer,
        # The index is rebuilt from this cache on startup; without it a new
        # sidecar process would answer every search with zero matches.
        index=EmbeddingIndex(cache_dir=cache_dir),
        version=__version__,
    )
    print(f"semantic {__version__} cache={cache_dir}", flush=True)
    SemanticServer(socket_path=socket_path, service=service).serve_forever()


if __name__ == "__main__":
    main()
