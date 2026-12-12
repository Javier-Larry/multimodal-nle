"""Unix-domain-socket JSON-lines server for the semantic sidecar."""

from __future__ import annotations

import os
import socket
import traceback
from pathlib import Path

from .protocol import ProtocolError, Response, failure, parse_request
from .service import SemanticService


class SemanticServer:
    def __init__(self, socket_path: Path, service: SemanticService) -> None:
        self._socket_path = socket_path
        self._service = service
        self._running = False
        self._shutdown = False

    def serve_forever(self) -> None:
        self._socket_path.parent.mkdir(parents=True, exist_ok=True)
        if self._socket_path.exists():
            self._socket_path.unlink()
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
            listener.bind(str(self._socket_path))
            os.chmod(self._socket_path, 0o600)
            listener.listen(8)
            print(
                f"semantic ready socket={self._socket_path}",
                flush=True,
            )
            self._running = True
            while self._running:
                connection, _ = listener.accept()
                with connection:
                    self._serve_connection(connection)
        self._socket_path.unlink(missing_ok=True)

    def _serve_connection(self, connection: socket.socket) -> None:
        reader = connection.makefile("rb")
        writer = connection.makefile("wb")
        try:
            for raw_line in reader:
                if not raw_line.strip():
                    continue
                response = self._dispatch(raw_line)
                writer.write(
                    response.model_dump_json().encode("utf-8") + b"\n"
                )
                writer.flush()
                if self._shutdown:
                    self._running = False
                    break
        finally:
            reader.close()
            writer.close()

    def _dispatch(self, raw_line: bytes) -> Response:
        self._shutdown = False
        try:
            request = parse_request(raw_line)
        except ProtocolError as error:
            return failure("invalid_request", str(error))
        try:
            response, shutdown = self._service.handle(request)
        except Exception as error:  # noqa: BLE001 - the server must stay alive
            traceback.print_exc()
            return failure("internal_error", f"{type(error).__name__}: {error}")
        self._shutdown = shutdown
        return response

