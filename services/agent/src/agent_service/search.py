"""DeepSeek Search API client for the agent's web_search host tool."""

from __future__ import annotations

from pydantic import BaseModel, ConfigDict, Field, ValidationError

from .protocol import WebSearchHit, WebSearchRequest, WebSearchResult
from .providers import ProviderError, Transport, UrllibTransport

MAX_CONTENT_CHARS = 4000
DEFAULT_SEARCH_BASE_URL = "https://api.deepseek.com/v1"


class _SearchApiHit(BaseModel):
    model_config = ConfigDict(extra="ignore")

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


class _SearchApiResponse(BaseModel):
    model_config = ConfigDict(extra="ignore")

    type: str = "text"
    results: list[_SearchApiHit] = Field(default_factory=list)


def parse_search_response(raw: dict[str, object], query: str) -> WebSearchResult:
    try:
        decoded = _SearchApiResponse.model_validate(raw)
    except ValidationError as error:
        raise ProviderError(
            "invalid_response", f"invalid search response: {error}"
        ) from error
    hits = [
        WebSearchHit(
            title=hit.title,
            url=hit.url,
            snippet=hit.snippet,
            summary=hit.summary,
            content=hit.content[:MAX_CONTENT_CHARS],
            site_name=hit.site_name,
            site_icon=hit.site_icon,
            date=hit.date,
            authority=hit.authority,
            rerank_score=hit.rerank_score,
        )
        for hit in decoded.results
    ]
    return WebSearchResult(query=query, results=hits)


class DeepSeekSearchClient:
    """Sends one DeepSeek Search API request; the key is never persisted."""

    def __init__(
        self,
        transport: Transport | None = None,
        default_base_url: str = DEFAULT_SEARCH_BASE_URL,
    ) -> None:
        self._transport = transport or UrllibTransport()
        self._default_base_url = default_base_url

    def search(self, request: WebSearchRequest) -> WebSearchResult:
        base = (request.base_url or self._default_base_url).rstrip("/")
        url = f"{base}/tools/search"
        headers = {
            "Authorization": f"Bearer {request.api_key.get_secret_value()}",
            "Content-Type": "application/json",
        }
        payload: dict[str, object] = {
            "type": "text",
            "query": request.query,
            "count": request.count,
            "need_content": request.need_content,
        }
        if request.ori_question:
            payload["ori_question"] = request.ori_question
        raw: dict[str, object] = self._transport.post_json(
            url, headers, payload, timeout=30
        )
        return parse_search_response(raw, query=request.query)


__all__ = [
    "DEFAULT_SEARCH_BASE_URL",
    "DeepSeekSearchClient",
    "MAX_CONTENT_CHARS",
    "parse_search_response",
]
