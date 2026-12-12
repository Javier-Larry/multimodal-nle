"""HTTP providers for the user's own cloud LLM key."""

from __future__ import annotations

import base64
import json
import urllib.error
import urllib.request
from dataclasses import dataclass
from typing import Any, Protocol, cast

from .protocol import ProviderConfig


class ProviderError(Exception):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass(frozen=True)
class StoryboardImage:
    label: str
    media_type: str
    data: bytes

    def data_url(self) -> str:
        encoded = base64.b64encode(self.data).decode("ascii")
        return f"data:{self.media_type};base64,{encoded}"

    def base64_data(self) -> str:
        return base64.b64encode(self.data).decode("ascii")


class Transport(Protocol):
    def post_json(
        self,
        url: str,
        headers: dict[str, str],
        payload: dict[str, object],
        timeout: float,
    ) -> dict[str, object]: ...


class UrllibTransport:
    def post_json(
        self,
        url: str,
        headers: dict[str, str],
        payload: dict[str, object],
        timeout: float,
    ) -> dict[str, object]:
        request = urllib.request.Request(
            url,
            data=json.dumps(payload).encode("utf-8"),
            headers={**headers, "Content-Type": "application/json"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                body = response.read()
        except urllib.error.HTTPError as error:
            detail = error.read().decode("utf-8", "replace")[:400]
            raise ProviderError("http_error", f"{error.code}: {detail}") from error
        except OSError as error:
            raise ProviderError("network_error", str(error)) from error
        try:
            decoded = json.loads(body)
        except json.JSONDecodeError as error:
            raise ProviderError(
                "invalid_response", "provider returned non-JSON"
            ) from error
        if not isinstance(decoded, dict):
            raise ProviderError("invalid_response", "provider returned a non-object")
        return cast(dict[str, object], decoded)


class Provider(Protocol):
    def complete(
        self,
        system: str,
        user: str,
        images: list[StoryboardImage],
    ) -> str: ...


def make_provider(
    config: ProviderConfig,
    transport: Transport | None = None,
) -> Provider:
    client = transport or UrllibTransport()
    if config.kind == "anthropic":
        return AnthropicProvider(config, client)
    if config.kind == "gemini":
        return GeminiProvider(config, client)
    return OpenAICompatibleProvider(config, client)


class OpenAICompatibleProvider:
    def __init__(self, config: ProviderConfig, transport: Transport) -> None:
        default_base = (
            "https://api.deepseek.com/v1"
            if config.kind == "deepseek"
            else "https://api.openai.com/v1"
        )
        base = (config.base_url or default_base).rstrip("/")
        self._url = f"{base}/chat/completions"
        self._config = config
        self._transport = transport

    def complete(
        self,
        system: str,
        user: str,
        images: list[StoryboardImage],
    ) -> str:
        content: list[dict[str, object]] = [{"type": "text", "text": user}]
        if self._config.include_images:
            content.extend(
                {
                    "type": "image_url",
                    "image_url": {"url": image.data_url()},
                }
                for image in images
            )
        payload: dict[str, object] = {
            "model": self._config.model,
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": content},
            ],
            "temperature": 0.4,
        }
        headers = {
            "Authorization": f"Bearer {self._config.api_key.get_secret_value()}"
        }
        data = self._transport.post_json(self._url, headers, payload, 180)
        try:
            choices = cast(list[dict[str, Any]], data["choices"])
            message = cast(dict[str, Any], choices[0]["message"])
            return str(message["content"])
        except (KeyError, IndexError, TypeError) as error:
            raise ProviderError(
                "invalid_response", "missing choices[0].message.content"
            ) from error


class AnthropicProvider:
    def __init__(self, config: ProviderConfig, transport: Transport) -> None:
        base = (config.base_url or "https://api.anthropic.com/v1").rstrip("/")
        self._url = f"{base}/messages"
        self._config = config
        self._transport = transport

    def complete(
        self,
        system: str,
        user: str,
        images: list[StoryboardImage],
    ) -> str:
        blocks: list[dict[str, object]] = [{"type": "text", "text": user}]
        if self._config.include_images:
            blocks.extend(
                {
                    "type": "image",
                    "source": {
                        "type": "base64",
                        "media_type": image.media_type,
                        "data": image.base64_data(),
                    },
                }
                for image in images
            )
        payload: dict[str, object] = {
            "model": self._config.model,
            "max_tokens": 2000,
            "temperature": 0.4,
            "system": system,
            "messages": [{"role": "user", "content": blocks}],
        }
        headers = {
            "x-api-key": self._config.api_key.get_secret_value(),
            "anthropic-version": "2023-06-01",
        }
        data = self._transport.post_json(self._url, headers, payload, 180)
        try:
            blocks = cast(list[dict[str, Any]], data["content"])
            return str(blocks[0]["text"])
        except (KeyError, IndexError, TypeError) as error:
            raise ProviderError(
                "invalid_response", "missing content[0].text"
            ) from error


class GeminiProvider:
    def __init__(self, config: ProviderConfig, transport: Transport) -> None:
        base = (
            config.base_url
            or "https://generativelanguage.googleapis.com/v1beta"
        ).rstrip("/")
        self._url = f"{base}/models/{config.model}:generateContent"
        self._config = config
        self._transport = transport

    def complete(
        self,
        system: str,
        user: str,
        images: list[StoryboardImage],
    ) -> str:
        parts: list[dict[str, object]] = [{"text": user}]
        if self._config.include_images:
            parts.extend(
                {
                    "inline_data": {
                        "mime_type": image.media_type,
                        "data": image.base64_data(),
                    }
                }
                for image in images
            )
        payload: dict[str, object] = {
            "systemInstruction": {"parts": [{"text": system}]},
            "contents": [{"role": "user", "parts": parts}],
            "generationConfig": {
                "temperature": 0.4,
                "responseMimeType": "application/json",
            },
        }
        headers = {
            "x-goog-api-key": self._config.api_key.get_secret_value()
        }
        data = self._transport.post_json(self._url, headers, payload, 180)
        try:
            candidates = cast(list[dict[str, Any]], data["candidates"])
            content = cast(dict[str, Any], candidates[0]["content"])
            parts = cast(list[dict[str, Any]], content["parts"])
            return str(parts[0]["text"])
        except (KeyError, IndexError, TypeError) as error:
            raise ProviderError(
                "invalid_response", "missing candidates[0].content.parts[0].text"
            ) from error
