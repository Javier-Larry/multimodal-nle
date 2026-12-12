import json

from agent_service.planning import Planner
from agent_service.protocol import PlanRequest
from agent_service.providers import StoryboardImage
from agent_service.service import AgentService


class ScriptedProvider:
    def __init__(self, answer: str) -> None:
        self._answer = answer

    def complete(self, system: str, user: str, images: list[StoryboardImage]) -> str:
        _ = system
        _ = user
        _ = images
        return self._answer


def make_request() -> PlanRequest:
    return PlanRequest.model_validate(
        {
            "method": "plan",
            "provider": {
                "kind": "deepseek",
                "model": "deepseek-chat",
                "api_key": "sk-test",
                "include_images": False,
            },
            "brief": {
                "title": "t",
                "target_duration_seconds": 3,
            },
            "media": [
                {"asset_id": "a", "path": "/tmp/a.mov", "duration_seconds": 10}
            ],
            "max_storyboard_frames": 0,
        }
    )


def test_plan_response() -> None:
    answer = json.dumps(
        {
            "title": "cut",
            "shots": [
                {"asset_id": "a", "source_in_seconds": 0, "duration_seconds": 3}
            ],
        }
    )
    planner = Planner(provider_factory=lambda config: ScriptedProvider(answer))
    service = AgentService(planner=planner, version="0.3.0")
    response, shutdown = service.handle(make_request())
    assert shutdown is False
    assert response.ok is True
    result = response.result or {}
    assert result["provider"] == "deepseek"
    assert result["storyboard_frames"] == 0
    plan = result["plan"]
    assert plan["title"] == "cut"


def test_invalid_plan_is_reported() -> None:
    planner = Planner(
        provider_factory=lambda config: ScriptedProvider('{"not":"a plan"}')
    )
    service = AgentService(planner=planner, version="0.3.0")
    response, _ = service.handle(make_request())
    assert response.ok is False
    assert response.error is not None
    assert response.error.code == "invalid_plan"


def test_status_lists_providers() -> None:
    request = PlanRequest.model_validate(
        {
            "method": "plan",
            "provider": {
                "kind": "openai",
                "model": "m",
                "api_key": "k",
                "include_images": False,
            },
            "brief": {"title": "t", "target_duration_seconds": 1},
            "media": [{"asset_id": "a", "path": "/tmp/a.mov", "duration_seconds": 1}],
        }
    )
    assert request.method == "plan"
