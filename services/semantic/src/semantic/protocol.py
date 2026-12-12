"""Newline-delimited JSON protocol shared with the Swift client."""

from __future__ import annotations

from typing import Annotated, Any, Literal

from pydantic import BaseModel, Field, TypeAdapter, ValidationError


class Word(BaseModel):
    start: float
    end: float
    text: str


class TranscriptSegment(BaseModel):
    start: float
    end: float
    text: str
    words: list[Word] = Field(default_factory=list)


class Scene(BaseModel):
    index: int = Field(ge=0)
    start: float = Field(ge=0)
    end: float = Field(ge=0)


class PingRequest(BaseModel):
    method: Literal["ping"]


class StatusRequest(BaseModel):
    method: Literal["status"]


class ShutdownRequest(BaseModel):
    method: Literal["shutdown"]


class AnalyzeAssetRequest(BaseModel):
    method: Literal["analyze_asset"]
    path: str = Field(min_length=1)
    asset_id: str = Field(min_length=1)
    transcribe: bool = True
    embed: bool = True


class SearchRequest(BaseModel):
    method: Literal["search"]
    query: str = Field(min_length=1, max_length=500)
    top_k: int = Field(default=5, ge=1, le=50)
    exclude_asset_ids: list[str] = Field(default_factory=list)


Request = Annotated[
    PingRequest
    | StatusRequest
    | ShutdownRequest
    | AnalyzeAssetRequest
    | SearchRequest,
    Field(discriminator="method"),
]

_REQUEST_ADAPTER: TypeAdapter[Request] = TypeAdapter(Request)


class PingResult(BaseModel):
    version: str


class StatusResult(BaseModel):
    version: str
    indexed_assets: int
    indexed_scenes: int


class AnalyzeResult(BaseModel):
    asset_id: str
    path: str
    duration: float
    transcript: list[TranscriptSegment]
    scenes: list[Scene]
    embedded_scenes: int
    whisper_model: str | None
    embed_model: str | None


class SearchMatch(BaseModel):
    asset_id: str
    scene_index: int
    start: float
    end: float
    score: float


class SearchResult(BaseModel):
    query: str
    matches: list[SearchMatch]


class ErrorInfo(BaseModel):
    code: str
    message: str


class Response(BaseModel):
    ok: bool
    result: dict[str, Any] | None = None
    error: ErrorInfo | None = None


class ProtocolError(Exception):
    """Raised when a line is not a valid request."""


def parse_request(line: bytes | str) -> Request:
    try:
        return _REQUEST_ADAPTER.validate_json(line)
    except ValidationError as error:
        raise ProtocolError(str(error)) from error


def success(result: BaseModel) -> Response:
    return Response(ok=True, result=result.model_dump())


def failure(code: str, message: str) -> Response:
    return Response(ok=False, error=ErrorInfo(code=code, message=message))
