import json
from typing import cast

from agent_service.protocol import ProviderConfig
from agent_service.providers import (
    AnthropicProvider,
    GeminiProvider,
    OpenAICompatibleProvider,
    StoryboardImage,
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
