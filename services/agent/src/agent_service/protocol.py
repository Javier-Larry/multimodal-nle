"""Newline-delimited JSON protocol for the agent sidecar."""

from __future__ import annotations

from typing import Annotated, Any, Literal

from pydantic import BaseModel, Field, SecretStr, TypeAdapter, ValidationError, field_validator, model_validator

ProviderKind = Literal["openai", "deepseek", "anthropic", "gemini", "custom", "ollama"]


class ProviderConfig(BaseModel):
    kind: ProviderKind
    model: str = Field(min_length=1, max_length=200)
    api_key: SecretStr = SecretStr("")
    base_url: str | None = None
    include_images: bool = True

    @model_validator(mode="after")
    def _key_requirement(self) -> ProviderConfig:
        # Ollama defaults to a local loopback endpoint and needs no key.
        if self.kind != "ollama" and not self.api_key.get_secret_value().strip():
            raise ValueError("api_key must not be empty")
        return self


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


class CheckRequest(BaseModel):
    """Verify one provider/key pair without producing editing output."""

    method: Literal["check"]
    provider: ProviderConfig


class ShutdownRequest(BaseModel):
    method: Literal["shutdown"]


class PlanRequest(BaseModel):
    method: Literal["plan"]
    provider: ProviderConfig
    brief: Brief
    media: list[MediaEntry] = Field(min_length=1)
    max_storyboard_frames: int = Field(default=6, ge=0, le=12)


class ToolDefinition(BaseModel):
    """One tool the model may call, with its JSON Schema arguments."""

    name: str = Field(min_length=1, max_length=80)
    description: str = Field(min_length=1)
    parameters: dict[str, Any]


class ToolCallPayload(BaseModel):
    id: str = Field(min_length=1)
    name: str = Field(min_length=1)
    # Normalised to an object for every provider. OpenAI sends a JSON string,
    # Anthropic and Gemini send objects; the caller never sees that difference.
    arguments: dict[str, Any]


class ChatMessage(BaseModel):
    role: Literal["system", "user", "assistant", "tool"]
    content: str | None = None
    tool_calls: list[ToolCallPayload] = Field(default_factory=list)
    tool_call_id: str | None = None
    name: str | None = None


class Usage(BaseModel):
    prompt_tokens: int = 0
    completion_tokens: int = 0
    total_tokens: int = 0


class TurnRequest(BaseModel):
    method: Literal["turn"]
    provider: ProviderConfig
    messages: list[ChatMessage] = Field(min_length=1)
    tools: list[ToolDefinition] = Field(default_factory=list)
    temperature: float = Field(default=0.4, ge=0, le=2)
    max_output_tokens: int = Field(default=1200, ge=1, le=16000)
    stream: bool = False


class TurnResult(BaseModel):
    message: ChatMessage
    usage: Usage
    provider: str
    model: str
    finish_reason: str | None = None


class FrameRef(BaseModel):
    path: str = Field(min_length=1)
    label: str | None = None


class CritiqueRequest(BaseModel):
    method: Literal["critique"]
    provider: ProviderConfig
    rubric: str = Field(min_length=1, max_length=4000)
    frames: list[FrameRef] = Field(min_length=1, max_length=12)


class CritiquePayload(BaseModel):
    verdict: Literal["pass", "revise"]
    score: int = Field(ge=0, le=100)
    issues: list[str] = Field(default_factory=list)
    suggestions: list[str] = Field(default_factory=list)


class CritiqueResult(CritiquePayload):
    usage: Usage
    provider: str
    model: str


class PlanShot(BaseModel):
    asset_id: str = Field(min_length=1)
    source_in_seconds: float = Field(ge=0)
    duration_seconds: float = Field(gt=0)


class PlanPayload(BaseModel):
    title: str = Field(min_length=1, max_length=120)
    shots: list[PlanShot] = Field(min_length=1, max_length=200)
    music_asset_id: str | None = None


class CouncilMedia(BaseModel):
    asset_id: str = Field(min_length=1)
    duration_seconds: float = Field(gt=0)
    label: str | None = None


class CouncilPerspective(BaseModel):
    id: str = Field(min_length=1, max_length=60)
    focus: str = Field(min_length=1, max_length=120)
    instruction: str = Field(min_length=1, max_length=500)


class CouncilRequest(BaseModel):
    """Narrow blind council call: text-only, plan proposals only, no tools."""

    method: Literal["council"]
    provider: ProviderConfig
    task: str = Field(min_length=1, max_length=4000)
    media: list[CouncilMedia] = Field(min_length=1, max_length=100)
    target_duration_seconds: float = Field(gt=0, le=3600)
    music_asset_id: str | None = None
    perspectives: list[CouncilPerspective] = Field(min_length=2, max_length=5)


class CouncilProposalResult(BaseModel):
    perspective: str
    plan: PlanPayload
    rationale: str
    self_score: float | None = None


class CouncilPeerReviewResult(BaseModel):
    reviewer: str
    ranking: list[str]
    critique: str


class CouncilResult(BaseModel):
    proposals: list[CouncilProposalResult]
    peer_reviews: list[CouncilPeerReviewResult]
    rejected_proposals: int = 0
    usage: Usage


class WebSearchRequest(BaseModel):
    """DeepSeek Search API call made on behalf of the agent's web_search tool."""

    method: Literal["web_search"]
    api_key: SecretStr
    query: str = Field(min_length=1, max_length=10000)
    count: int = Field(default=5, ge=1, le=10)
    need_content: bool = False
    ori_question: str | None = Field(default=None, min_length=1, max_length=10000)
    base_url: str | None = Field(default=None, min_length=1, max_length=500)

    @field_validator("api_key")
    @classmethod
    def _key_required(cls, value: SecretStr) -> SecretStr:
        if not value.get_secret_value().strip():
            raise ValueError("api_key must not be empty")
        return value

    @field_validator("query")
    @classmethod
    def _query_not_blank(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("query must not be blank")
        return value


class WebSearchHit(BaseModel):
    title: str
    url: str
    snippet: str = ""
    summary: str = ""
    content: str = ""
    site_name: str | None = None
    site_icon: str | None = None
    date: str | None = None
    authority: int | None = None
    rerank_score: float = 0.0


class WebSearchResult(BaseModel):
    query: str
    results: list[WebSearchHit]


Request = Annotated[
    PingRequest
    | StatusRequest
    | CheckRequest
    | ShutdownRequest
    | PlanRequest
    | TurnRequest
    | CritiqueRequest
    | CouncilRequest
    | WebSearchRequest,
    Field(discriminator="method"),
]

_REQUEST_ADAPTER: TypeAdapter[Request] = TypeAdapter(Request)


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


class CheckResult(BaseModel):
    model: str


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
