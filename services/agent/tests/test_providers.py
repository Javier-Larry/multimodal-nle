import json
from typing import cast

from agent_service.protocol import ProviderConfig
from agent_service.providers import (
    AnthropicProvider,
    GeminiProvider,
    OpenAICompatibleProvider,
    ProviderError,
    StoryboardImage,
    _http_error,
    effective_provider_config,
)


class FakeTransport:
    def __init__(self, response: dict[str, object]) -> None:
        self.response = response
        self.calls: list[tuple[str, dict[str, str], dict[str, object]]] = []

    def post_json(
        self,
        url: str,
        headers: dict[str, str],
        payload: dict[str, object],
        timeout: float,
    ) -> dict[str, object]:
        _ = timeout
        self.calls.append((url, headers, payload))
        return self.response


def config(kind: str, include_images: bool = True) -> ProviderConfig:
    return ProviderConfig.model_validate(
        {
            "kind": kind,
            "model": "model-1",
            "api_key": "sk-test",
            "include_images": include_images,
        }
    )


def image() -> StoryboardImage:
    return StoryboardImage(label="a", media_type="image/jpeg", data=b"abc")


def test_deepseek_image_requests_use_the_vision_model() -> None:
    deepseek = ProviderConfig.model_validate(
        {
            "kind": "deepseek",
            "model": "deepseek-chat",
            "api_key": "sk-test",
            "include_images": True,
        }
    )
    with_images = effective_provider_config(deepseek, has_images=True)
    assert with_images.model == "deepseek-flash"
    assert effective_provider_config(deepseek, has_images=False).model == "deepseek-chat"
    # Only DeepSeek's default text model is redirected.
    assert effective_provider_config(config("openai"), has_images=True).model == "model-1"
    custom = deepseek.model_copy(update={"model": "deepseek-reasoner"})
    assert effective_provider_config(custom, has_images=True).model == "deepseek-reasoner"


def test_common_http_failures_are_actionable() -> None:
    cases = {
        401: ("invalid_api_key", "无效"),
        402: ("insufficient_balance", "余额"),
        429: ("rate_limited", "频繁"),
        503: ("provider_unavailable", "不可用"),
    }
    for status, (code, hint) in cases.items():
        error: ProviderError = _http_error(status, "detail")
        assert error.code == code
        assert hint in error.message
    generic = _http_error(400, "bad request")
    assert generic.code == "http_error"
    assert "bad request" in generic.message


def test_openai_compatible_payload() -> None:
    transport = FakeTransport(
        {"choices": [{"message": {"content": "{\"title\":\"t\"}"}}]}
    )
    provider = OpenAICompatibleProvider(config("openai"), transport)
    text = provider.complete("system", "user", [image()])
    assert text.startswith('{"title"')
    url, headers, payload = transport.calls[0]
    assert url == "https://api.openai.com/v1/chat/completions"
    assert headers["Authorization"] == "Bearer sk-test"
    messages = cast(list[dict[str, object]], payload["messages"])
    content = cast(list[dict[str, object]], messages[1]["content"])
    assert content[1]["type"] == "image_url"


def test_image_can_be_disabled() -> None:
    transport = FakeTransport({"choices": [{"message": {"content": "{}"}}]})
    provider = OpenAICompatibleProvider(config("openai", include_images=False), transport)
    provider.complete("system", "user", [image()])
    messages = cast(list[dict[str, object]], transport.calls[0][2]["messages"])
    content = cast(list[dict[str, object]], messages[1]["content"])
    assert len(content) == 1


def test_deepseek_default_base_url() -> None:
    transport = FakeTransport({"choices": [{"message": {"content": "{}"}}]})
    provider = OpenAICompatibleProvider(config("deepseek"), transport)
    provider.complete("system", "user", [])
    assert transport.calls[0][0] == "https://api.deepseek.com/v1/chat/completions"


def test_anthropic_payload() -> None:
    transport = FakeTransport({"content": [{"text": "{}"}]})
    provider = AnthropicProvider(config("anthropic"), transport)
    provider.complete("system", "user", [image()])
    url, headers, payload = transport.calls[0]
    assert url == "https://api.anthropic.com/v1/messages"
    assert headers["x-api-key"] == "sk-test"
    messages = cast(list[dict[str, object]], payload["messages"])
    blocks = cast(list[dict[str, object]], messages[0]["content"])
    source = cast(dict[str, object], blocks[1]["source"])
    assert source["type"] == "base64"


def test_gemini_payload() -> None:
    transport = FakeTransport(
        {"candidates": [{"content": {"parts": [{"text": "{}"}]}}]}
    )
    provider = GeminiProvider(config("gemini"), transport)
    provider.complete("system", "user", [image()])
    url, headers, payload = transport.calls[0]
    assert url.endswith("/models/model-1:generateContent")
    assert headers["x-goog-api-key"] == "sk-test"
    contents = cast(list[dict[str, object]], payload["contents"])
    parts = cast(list[dict[str, object]], contents[0]["parts"])
    assert "inline_data" in parts[1]


def test_missing_key_is_rejected() -> None:
    import pytest

    with pytest.raises(ValueError):
        ProviderConfig.model_validate(
            {"kind": "openai", "model": "m", "api_key": "  "}
        )


def test_json_roundtrip_keeps_secret_out_of_dump() -> None:
    provider = ProviderConfig.model_validate(
        {"kind": "openai", "model": "m", "api_key": "sk-secret"}
    )
    dumped = json.dumps(provider.model_dump(mode="json"))
    assert "sk-secret" not in dumped
