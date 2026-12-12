"""Request dispatch for the agent sidecar."""

from __future__ import annotations

from .planning import Planner, PlanValidationError, provider_names
from .protocol import (
    PingRequest,
    PingResult,
    PlanRequest,
    PlanResult,
    Request,
    Response,
    ShutdownRequest,
    StatusRequest,
    StatusResult,
    failure,
    success,
)
from .providers import ProviderError
from .storyboard import extract_storyboard


class AgentService:
    def __init__(self, planner: Planner, version: str) -> None:
        self._planner = planner
        self._version = version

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
        return failure("invalid_request", f"unsupported method {request.method}"), False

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
