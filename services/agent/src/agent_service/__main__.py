"""Entrypoint for the agent sidecar."""

from __future__ import annotations

import argparse
import os
from pathlib import Path

from . import __version__
from .planning import Planner
from .server import AgentServer
from .service import AgentService


def repo_root() -> Path:
    override = os.environ.get("REPO_ROOT")
    return Path(override) if override else Path.cwd()


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Multimodal NLE agent sidecar (cloud planner with user key)"
    )
    parser.add_argument(
        "--socket",
        type=Path,
        default=repo_root() / "tools/.cache/run/agent.sock",
    )
    arguments = parser.parse_args()
    socket_path = Path(arguments.socket)
    service = AgentService(planner=Planner(), version=__version__)
    print(f"agent {__version__} socket={socket_path}", flush=True)
    AgentServer(socket_path=socket_path, service=service).serve_forever()


if __name__ == "__main__":
    main()
