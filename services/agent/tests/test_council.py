import json
from collections.abc import Callable
from typing import Any

from agent_service.planning import Planner
from agent_service.protocol import (
    CouncilRequest,
    ProviderConfig,
    Usage,
    parse_request,
)
from agent_service.providers import (
    Completion,
    OpenAICompatibleProvider,
    StoryboardImage,
)
from agent_service.service import AgentService


class ScriptedTurnProvider:
    def __init__(self, answers: list[str]) -> None:
        self._answers = list(answers)
        self.prompts: list[tuple[str | None, str]] = []

    def turn(
        self,
        system: str | None,
        messages: list[Any],
        tools: list[Any],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
    ) -> Completion:
        _ = temperature, max_output_tokens, images
        assert tools == []
        prompt = str(messages[0].content)
        self.prompts.append((system, prompt))
        return Completion(
            content=self._answers.pop(0),
            tool_calls=[],
            usage=Usage(prompt_tokens=10, completion_tokens=5, total_tokens=15),
        )

    def stream_turn(
        self,
        system: str | None,
        messages: list[Any],
        tools: list[Any],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
        emit: Callable[[str], None],
    ) -> Completion:
        _ = system, messages, tools, temperature, max_output_tokens, images, emit
        raise NotImplementedError


def make_council_request() -> CouncilRequest:
    return CouncilRequest.model_validate(
        {
            "method": "council",
            "provider": {
                "kind": "ollama",
                "model": "llama3.2",
                "include_images": False,
            },
            "task": "城市夜跑短片",
            "media": [
                {"asset_id": "a", "duration_seconds": 10, "label": "A"},
                {"asset_id": "b", "duration_seconds": 10, "label": "B"},
            ],
            "target_duration_seconds": 4,
            "perspectives": [
                {"id": "rhythm", "focus": "节奏", "instruction": "卡点"},
                {"id": "story", "focus": "叙事", "instruction": "钩子"},
            ],
        }
    )


def proposal(asset: str, score: float = 0.9) -> str:
    return json.dumps(
        {
            "title": "cut",
            "shots": [
                {"asset_id": asset, "source_in_seconds": 0, "duration_seconds": 4}
            ],
            "rationale": "why",
            "self_score": score,
        }
    )


def service_with(provider: ScriptedTurnProvider) -> AgentService:
    return AgentService(
        planner=Planner(),
        version="0.4.0",
        provider_factory=lambda config: provider,
    )


def test_ollama_provider_needs_no_key_and_defaults_to_loopback() -> None:
    config = ProviderConfig.model_validate(
        {"kind": "ollama", "model": "llama3.2", "include_images": False}
    )
    assert config.api_key.get_secret_value() == ""

    class Transport:
        def __init__(self) -> None:
            self.calls: list[tuple[str, dict[str, str]]] = []

        def post_json(
            self,
            url: str,
            headers: dict[str, str],
            payload: dict[str, object],
            timeout: float,
        ) -> dict[str, object]:
            _ = payload, timeout
            self.calls.append((url, headers))
            return {"choices": [{"message": {"content": "{}"}}]}

    transport = Transport()
    provider = OpenAICompatibleProvider(config, transport)
    assert provider.complete("s", "u", []) == "{}"
    assert transport.calls[0][0] == "http://localhost:11434/v1/chat/completions"
    assert "Authorization" not in transport.calls[0][1]


def test_council_blind_peer_reviews_and_usage() -> None:
    answers = [
        proposal("a", 0.99),
        proposal("b", 0.1),
        json.dumps({"ranking": ["A", "B"], "critique": "更好"}),
        json.dumps({"ranking": ["B", "A"], "critique": "不同"}),
    ]
    provider = ScriptedTurnProvider(answers)
    response, _ = service_with(provider).handle(make_council_request())
    assert response.ok is True
    result = response.result or {}
    assert len(result["proposals"]) == 2
    assert {p["perspective"] for p in result["proposals"]} == {"rhythm", "story"}
    assert result["rejected_proposals"] == 0
    assert len(result["peer_reviews"]) == 2
    assert sorted(result["peer_reviews"][0]["ranking"]) == ["rhythm", "story"]
    assert result["usage"]["total_tokens"] == 60
    # Peer prompts are blind: no author perspective ids or self scores.
    review_prompt = provider.prompts[2][1]
    assert "self_score" not in review_prompt
    payload = json.loads(review_prompt.split("\n", 1)[1])
    assert payload["review_focus"]["id"] == "rhythm"
    for item in payload["proposals"]:
        assert set(item) == {"label", "proposal"}
        assert "self_score" not in item["proposal"]


def test_council_drops_invalid_proposals_and_skips_bad_reviews() -> None:
    answers = [
        "not json",
        proposal("b"),
        json.dumps({"ranking": ["A"], "critique": "bad labels"}),
        json.dumps({"ranking": ["A"], "critique": "bad labels"}),
    ]
    provider = ScriptedTurnProvider(answers)
    response, _ = service_with(provider).handle(make_council_request())
    assert response.ok is True
    result = response.result or {}
    assert len(result["proposals"]) == 1
    assert result["rejected_proposals"] == 1
    assert result["peer_reviews"] == []


def test_council_all_invalid_returns_empty_for_swift_fallback() -> None:
    provider = ScriptedTurnProvider(["nope", "{}"])
    response, _ = service_with(provider).handle(make_council_request())
    assert response.ok is True
    result = response.result or {}
    assert result["proposals"] == []
    assert result["rejected_proposals"] == 2


def test_council_request_roundtrips() -> None:
    request = make_council_request()
    parsed = parse_request(request.model_dump_json())
    assert isinstance(parsed, CouncilRequest)
    assert parsed.method == "council"
