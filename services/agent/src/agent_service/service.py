"""Request dispatch for the agent sidecar."""

from __future__ import annotations

from collections.abc import Callable
from pathlib import Path
from typing import Any

from .planning import Planner, PlanValidationError, provider_names
from .protocol import (
    ChatMessage,
    CritiqueRequest,
    CritiqueResult,
    ErrorInfo,
    PingRequest,
    PingResult,
    PlanRequest,
    PlanResult,
    ProviderConfig,
    Request,
    Response,
    ShutdownRequest,
    StatusRequest,
    StatusResult,
    TurnRequest,
    TurnResult,
    failure,
    success,
)
from .providers import (
    ProviderError,
    StoryboardImage,
    TurnProvider,
    make_turn_provider,
)
from .review import CRITIQUE_SYSTEM, CritiqueValidationError, build_prompt, parse_critique
from .storyboard import extract_storyboard

MAX_CRITIQUE_BYTES = 20_000_000
EventSink = Callable[[dict[str, object]], None]


class AgentService:
    def __init__(
        self,
        planner: Planner,
        version: str,
        provider_factory: Callable[[ProviderConfig], TurnProvider] = make_turn_provider,
    ) -> None:
        self._planner = planner
        self._version = version
        self._provider_factory = provider_factory

    def handle(self, request: Request) -> tuple[Response, bool]:
        if isinstance(request, PingRequest):
            return success(PingResult(version=self._version)), False
        if isinstance(request, StatusRequest):
            return (
                success(
                    StatusResult(
                        version=self._version,
                        providers=provider_names(),
                    )
                ),
                False,
            )
        if isinstance(request, ShutdownRequest):
            return Response(ok=True), True
        if isinstance(request, PlanRequest):
            return self._plan(request), False
        if isinstance(request, TurnRequest):
            return self._turn(request), False
        if isinstance(request, CritiqueRequest):
            return self._critique(request), False
        return failure("invalid_request", f"unsupported method {request.method}"), False

    def stream_turn(self, request: TurnRequest, emit: EventSink) -> None:
        """Run one streamed turn, forwarding text deltas then `done` or `error`.

        The terminal event always exists so the caller can stop reading.
        """
        provider = self._provider_factory(request.provider)

        def delta(text: str) -> None:
            emit({"event": "text_delta", "text": text})

        try:
            completion = provider.stream_turn(
                system=None,
                messages=request.messages,
                tools=request.tools,
                temperature=request.temperature,
                max_output_tokens=request.max_output_tokens,
                images=[],
                emit=delta,
            )
        except ProviderError as error:
            emit({"event": "error", "error": ErrorInfo(code=error.code, message=error.message).model_dump()})
            return
        except Exception as error:  # noqa: BLE001 - the stream must terminate
            emit(
                {
                    "event": "error",
                    "error": ErrorInfo(
                        code="internal_error",
                        message=f"{type(error).__name__}: {error}",
                    ).model_dump(),
                }
            )
            return
        emit({"event": "done", "result": self._turn_result(request, completion).model_dump()})

    def _turn(self, request: TurnRequest) -> Response:
        provider = self._provider_factory(request.provider)
        try:
            completion = provider.turn(
                system=None,
                messages=request.messages,
                tools=request.tools,
                temperature=request.temperature,
                max_output_tokens=request.max_output_tokens,
                images=[],
            )
        except ProviderError as error:
            return failure(error.code, error.message)
        return success(self._turn_result(request, completion))

    def _turn_result(self, request: TurnRequest, completion: Any) -> TurnResult:
        return TurnResult(
            message=ChatMessage(
                role="assistant",
                content=completion.content or None,
                tool_calls=completion.tool_calls,
            ),
            usage=completion.usage,
            provider=request.provider.kind,
            model=request.provider.model,
            finish_reason=completion.finish_reason,
        )

    def _critique(self, request: CritiqueRequest) -> Response:
        images: list[StoryboardImage] = []
        total_bytes = 0
        for frame in request.frames:
            path = Path(frame.path)
            if not path.is_file():
                return failure("invalid_argument", f"frame not found: {path.name}")
            data = path.read_bytes()
            total_bytes += len(data)
            if total_bytes > MAX_CRITIQUE_BYTES:
                return failure("invalid_argument", "frames exceed 20 MB in total")
            media_type = "image/png" if path.suffix.lower() == ".png" else "image/jpeg"
            images.append(
                StoryboardImage(
                    label=frame.label or path.name,
                    media_type=media_type,
                    data=data,
                )
            )
        provider = self._provider_factory(request.provider)
        prompt = build_prompt(request.rubric, [image.label for image in images])
        current = prompt
        last_error = "unknown error"
        usage = None
        for _ in range(2):
            try:
                completion = provider.turn(
                    system=CRITIQUE_SYSTEM,
                    messages=[ChatMessage(role="user", content=current)],
                    tools=[],
                    temperature=0.2,
                    max_output_tokens=800,
                    images=images,
                )
            except ProviderError as error:
                return failure(error.code, error.message)
            usage = completion.usage
            try:
                payload = parse_critique(completion.content)
            except (CritiqueValidationError, ValueError) as error:
                last_error = str(error)
                current = (
                    prompt
                    + "\n\nYour previous answer was invalid: "
                    + last_error
                    + "\nReturn corrected JSON only."
                )
                continue
            return success(
                CritiqueResult(
                    **payload.model_dump(),
                    usage=usage,
                    provider=request.provider.kind,
                    model=request.provider.model,
                )
            )
        return failure("invalid_critique", f"invalid critique after retry: {last_error}")

    def _plan(self, request: PlanRequest) -> Response:
        images = (
            extract_storyboard(request.media, request.max_storyboard_frames)
            if request.provider.include_images
            else []
        )
        try:
            payload = self._planner.plan(request, images)
        except PlanValidationError as error:
            return failure("invalid_plan", str(error))
        except ProviderError as error:
            return failure(error.code, error.message)
        return success(
            PlanResult(
                plan=payload,
                provider=request.provider.kind,
                model=request.provider.model,
                storyboard_frames=len(images),
            )
        )
