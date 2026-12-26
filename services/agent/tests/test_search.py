import pytest
from pydantic import ValidationError

from agent_service.planning import Planner
from agent_service.protocol import (
    WebSearchRequest,
    parse_request,
)
from agent_service.providers import ProviderError
from agent_service.search import DeepSeekSearchClient
from agent_service.service import AgentService


class FakeTransport:
    def __init__(
        self,
        response: dict[str, object] | None = None,
        error: ProviderError | None = None,
    ) -> None:
        self.response = response or {}
        self.error = error
        self.calls: list[tuple[str, dict[str, str], dict[str, object], float]] = []

    def post_json(
        self,
        url: str,
        headers: dict[str, str],
        payload: dict[str, object],
        timeout: float,
    ) -> dict[str, object]:
        self.calls.append((url, headers, payload, timeout))
        if self.error is not None:
            raise self.error
        return self.response


def make_request(**overrides: object) -> WebSearchRequest:
    data: dict[str, object] = {
        "method": "web_search",
        "api_key": "sk-search-test",
        "query": "城市夜跑 B-roll",
        "count": 3,
        "need_content": True,
        "base_url": "https://api.deepseek.com/v1",
    }
    data.update(overrides)
    return WebSearchRequest.model_validate(data)


def test_search_posts_to_deepseek_and_maps_results() -> None:
    transport = FakeTransport(
        {
            "type": "text",
            "results": [
                {
                    "rerank_score": 2.1,
                    "title": "夜跑拍摄指南",
                    "url": "https://example.com/night-run",
                    "snippet": "短摘要",
                    "summary": "长摘要",
                    "content": "x" * 5000,
                    "site_name": "Example",
                    "site_icon": None,
                    "date": "2026-12-01T08:00:00+08:00",
                    "authority": 3,
                }
            ],
        }
    )
    client = DeepSeekSearchClient(transport=transport)
    result = client.search(make_request())

    assert len(transport.calls) == 1
    url, headers, payload, timeout = transport.calls[0]
    assert url == "https://api.deepseek.com/v1/tools/search"
    assert headers["Authorization"] == "Bearer sk-search-test"
    assert payload == {
        "type": "text",
        "query": "城市夜跑 B-roll",
        "count": 3,
        "need_content": True,
    }
    assert timeout == 30
    assert result.query == "城市夜跑 B-roll"
    assert len(result.results) == 1
    hit = result.results[0]
    assert hit.title == "夜跑拍摄指南"
    assert hit.url == "https://example.com/night-run"
    assert hit.site_name == "Example"
    assert hit.rerank_score == 2.1
    assert len(hit.content) == 4000
    assert "sk-search-test" not in repr(result)


def test_search_requires_key_and_non_blank_query() -> None:
    with pytest.raises(ValidationError):
        make_request(api_key="")
    with pytest.raises(ValidationError):
        make_request(api_key="   ")
    with pytest.raises(ValidationError):
        make_request(query="   ")


def test_search_roundtrips_as_request() -> None:
    request = make_request()
    parsed = parse_request(request.model_dump_json())
    assert isinstance(parsed, WebSearchRequest)
    assert parsed.method == "web_search"
    assert parsed.base_url == "https://api.deepseek.com/v1"


def test_service_maps_search_errors_and_success() -> None:
    transport = FakeTransport(error=ProviderError("http_error", "401: bad key"))
    service = AgentService(
        planner=Planner(),
        version="0.5.0",
        search_client=DeepSeekSearchClient(transport=transport),
    )
    response, shutdown = service.handle(make_request())
    assert shutdown is False
    assert response.ok is False
    assert response.error is not None
    assert response.error.code == "http_error"

    bad = FakeTransport({"type": "text", "results": [{"title": "missing url"}]})
    service = AgentService(
        planner=Planner(),
        version="0.5.0",
        search_client=DeepSeekSearchClient(transport=bad),
    )
    response, _ = service.handle(make_request())
    assert response.ok is False
    assert response.error is not None
    assert response.error.code == "invalid_response"

    good = FakeTransport(
        {"type": "text", "results": [{"title": "A", "url": "https://a.example"}]}
    )
    service = AgentService(
        planner=Planner(),
        version="0.5.0",
        search_client=DeepSeekSearchClient(transport=good),
    )
    response, _ = service.handle(make_request(count=1, need_content=False))
    assert response.ok is True
    assert response.result is not None
    assert response.result["query"] == "城市夜跑 B-roll"
    assert response.result["results"][0]["url"] == "https://a.example"
