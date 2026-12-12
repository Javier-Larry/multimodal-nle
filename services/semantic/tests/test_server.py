import json
import socket
import tempfile
import threading
import time
from pathlib import Path
from typing import cast

import numpy as np
from numpy.typing import NDArray

from semantic.analysis import AssetAnalysis
from semantic.index import EmbeddingIndex
from semantic.media import SceneSlice
from semantic.protocol import AnalyzeAssetRequest, TranscriptSegment, Word
from semantic.server import SemanticServer
from semantic.service import SemanticService


class FakeAnalyzer:
    def __init__(self) -> None:
        self._vectors = np.array(
            [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float32
        )

    def analyze(self, request: AnalyzeAssetRequest) -> AssetAnalysis:
        transcript = [
            TranscriptSegment(
                start=0.2,
                end=1.4,
                text="今天聊聊夜景",
                words=[
                    Word(start=0.2, end=0.6, text="今天"),
                    Word(start=0.6, end=1.4, text="聊聊夜景"),
                ],
            )
        ]
        scenes = [SceneSlice(0, 0.0, 4.0), SceneSlice(1, 4.0, 8.0)]
        return AssetAnalysis(
            asset_id=request.asset_id,
            path=request.path,
            duration=8.0,
            transcript=transcript,
            scenes=scenes,
            embeddings=self._vectors,
            whisper_model="fake-whisper",
            embed_model="fake-siglip",
        )

    def text_embedding(self, text: str) -> NDArray[np.float32]:
        return np.array([1.0, 0.0, 0.0], dtype=np.float32)


class Client:
    def __init__(self, connection: socket.socket) -> None:
        self._reader = connection.makefile("rb")
        self._writer = connection.makefile("wb")

    def send(self, payload: dict[str, object]) -> dict[str, object]:
        self._writer.write(
            json.dumps(payload, ensure_ascii=False).encode("utf-8") + b"\n"
        )
        self._writer.flush()
        line = self._reader.readline()
        assert line, "server closed the connection"
        return cast(dict[str, object], json.loads(line))


def test_socket_roundtrip() -> None:
    with tempfile.TemporaryDirectory() as directory:
        socket_path = Path(directory) / "semantic.sock"
        service = SemanticService(
            analyzer=FakeAnalyzer(),
            index=EmbeddingIndex(),
            version="0.2.0",
        )
        server = SemanticServer(socket_path=socket_path, service=service)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        deadline = time.time() + 5
        while not socket_path.exists() and time.time() < deadline:
            time.sleep(0.01)
        assert socket_path.exists()

        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
            connection.connect(str(socket_path))
            client = Client(connection)

            ping = client.send({"method": "ping"})
            assert ping["ok"] is True

            analyzed = client.send(
                {
                    "method": "analyze_asset",
                    "path": "/tmp/talk.mov",
                    "asset_id": "talk",
                }
            )
            assert analyzed["ok"] is True
            result = cast(dict[str, object], analyzed["result"])
            assert result["embedded_scenes"] == 2
            transcript = cast(list[dict[str, object]], result["transcript"])
            assert transcript[0]["text"] == "今天聊聊夜景"

            status = client.send({"method": "status"})
            assert cast(dict[str, object], status["result"])["indexed_scenes"] == 2

            searched = client.send(
                {"method": "search", "query": "夜景", "top_k": 2}
            )
            assert searched["ok"] is True
            matches = cast(
                list[dict[str, object]],
                cast(dict[str, object], searched["result"])["matches"],
            )
            assert len(matches) == 2
            assert matches[0]["asset_id"] == "talk"
            assert cast(float, matches[0]["score"]) >= cast(
                float, matches[1]["score"]
            )

            shutdown = client.send({"method": "shutdown"})
            assert shutdown["ok"] is True

        thread.join(timeout=5)
        assert not thread.is_alive()


def test_invalid_request_does_not_kill_the_server() -> None:
    with tempfile.TemporaryDirectory() as directory:
        socket_path = Path(directory) / "semantic.sock"
        service = SemanticService(
            analyzer=FakeAnalyzer(),
            index=EmbeddingIndex(),
            version="0.2.0",
        )
        server = SemanticServer(socket_path=socket_path, service=service)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        deadline = time.time() + 5
        while not socket_path.exists() and time.time() < deadline:
            time.sleep(0.01)

        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
            connection.connect(str(socket_path))
            client = Client(connection)
            bad = client.send({"method": "nope"})
            assert bad["ok"] is False
            error = cast(dict[str, object], bad["error"])
            assert error["code"] == "invalid_request"
            assert client.send({"method": "ping"})["ok"] is True
            client.send({"method": "shutdown"})

        thread.join(timeout=5)
