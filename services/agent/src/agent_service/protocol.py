"""Newline-delimited JSON protocol for the agent sidecar."""

from __future__ import annotations

from typing import Annotated, Any, Literal

from pydantic import BaseModel, Field, SecretStr, TypeAdapter, ValidationError, field_validator


class ProviderConfig(BaseModel):
    kind: Literal["openai", "deepseek", "anthropic", "gemini", "custom"]
    model: str = Field(min_length=1, max_length=200)
    api_key: SecretStr
    base_url: str | None = None
    include_images: bool = True

    @field_validator("api_key")
    @classmethod
    def _non_empty_key(cls, value: SecretStr) -> SecretStr:
        if not value.get_secret_value().strip():
            raise ValueError("api_key must not be empty")
        return value


class Brief(BaseModel):
    title: str = "自动混剪"
    style: Literal["energetic", "cinematic", "vlog", "documentary"] = "energetic"
    pacing: Literal["fastCut", "moderate", "slowBurn"] = "fastCut"
    target_duration_seconds: float = Field(gt=0, le=3600)
    platform: str = Field(default="horizontal16x9", max_length=40)


class MediaEntry(BaseModel):
    asset_id: str = Field(min_length=1)
    path: str = Field(min_length=1)
    duration_seconds: float = Field(gt=0)
    label: str | None = None
    transcript: str | None = None
    scene_times: list[float] = Field(default_factory=list)


class PingRequest(BaseModel):
    method: Literal["ping"]


class StatusRequest(BaseModel):
    method: Literal["status"]


class ShutdownRequest(BaseModel):
    method: Literal["shutdown"]


class PlanRequest(BaseModel):
    method: Literal["plan"]
    provider: ProviderConfig
    brief: Brief
    media: list[MediaEntry] = Field(min_length=1)
    max_storyboard_frames: int = Field(default=6, ge=0, le=12)


Request = Annotated[
    PingRequest | StatusRequest | ShutdownRequest | PlanRequest,
    Field(discriminator="method"),
]

_REQUEST_ADAPTER: TypeAdapter[Request] = TypeAdapter(Request)


class PlanShot(BaseModel):
    asset_id: str = Field(min_length=1)
    source_in_seconds: float = Field(ge=0)
    duration_seconds: float = Field(gt=0)


class PlanPayload(BaseModel):
    title: str = Field(min_length=1, max_length=120)
    shots: list[PlanShot] = Field(min_length=1, max_length=200)
    music_asset_id: str | None = None


class PlanResult(BaseModel):
    plan: PlanPayload
    provider: str
    model: str
    storyboard_frames: int


class PingResult(BaseModel):
    version: str


class StatusResult(BaseModel):
    version: str
    providers: list[str]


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

