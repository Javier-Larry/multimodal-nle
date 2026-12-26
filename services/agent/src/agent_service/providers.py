"""HTTP providers for the user's own cloud LLM key."""

from __future__ import annotations

import base64
import json
import urllib.error
import urllib.request
from collections.abc import Callable, Iterator
from dataclasses import dataclass
from typing import Any, Protocol, cast

from .protocol import (
    ChatMessage,
    ProviderConfig,
    ToolCallPayload,
    ToolDefinition,
    Usage,
)


class ProviderError(Exception):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


def _http_error(status: int, detail: str) -> ProviderError:
    """Translate common provider rejections into user-facing, actionable text."""
    if status == 401:
        return ProviderError(
            "invalid_api_key",
            "DeepSeek API key 无效或已过期，请检查后重试。",
        )
    if status == 402:
        return ProviderError(
            "insufficient_balance",
            "DeepSeek 账户余额不足，请充值后重试。",
        )
    if status == 429:
        return ProviderError(
            "rate_limited",
            "DeepSeek 请求过于频繁，请稍等片刻再试。",
        )
    if status >= 500:
        return ProviderError(
            "provider_unavailable",
            "DeepSeek 服务暂时不可用，请稍后重试。",
        )
    return ProviderError("http_error", f"{status}: {detail}")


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
            raise _http_error(error.code, detail) from error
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

    def post_sse(
        self,
        url: str,
        headers: dict[str, str],
        payload: dict[str, object],
        timeout: float,
    ) -> Iterator[str]:
        request = urllib.request.Request(
            url,
            data=json.dumps(payload).encode("utf-8"),
            headers={
                **headers,
                "Content-Type": "application/json",
                "Accept": "text/event-stream",
            },
            method="POST",
        )
        try:
            response = urllib.request.urlopen(request, timeout=timeout)
        except urllib.error.HTTPError as error:
            detail = error.read().decode("utf-8", "replace")[:400]
            raise _http_error(error.code, detail) from error
        except OSError as error:
            raise ProviderError("network_error", str(error)) from error
        try:
            for raw in response:
                yield raw.decode("utf-8", "replace").rstrip("\r\n")
        finally:
            response.close()


class Provider(Protocol):
    """One-shot completion, used by the JSON planner."""

    def complete(
        self,
        system: str,
        user: str,
        images: list[StoryboardImage],
    ) -> str: ...


class TurnProvider(Protocol):
    """Conversational tool-calling provider, used by the edit agent."""

    def turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
    ) -> Completion: ...

    def stream_turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
        emit: Callable[[str], None],
    ) -> Completion: ...


DEEPSEEK_VISION_MODEL = "deepseek-flash"


def effective_provider_config(
    config: ProviderConfig, *, has_images: bool
) -> ProviderConfig:
    """Route image-bearing requests to the model that can actually see them.

    DeepSeek documents image input on ``deepseek-flash`` while ``deepseek-chat``
    is the default text/tool model. Sending frames to the text model makes the
    whole plan fail, so the vision model is used only when images are attached.
    """
    if has_images and config.kind == "deepseek" and config.model == "deepseek-chat":
        return config.model_copy(update={"model": DEEPSEEK_VISION_MODEL})
    return config


def _make_concrete(
    config: ProviderConfig,
    transport: Transport | None,
) -> AnthropicProvider | GeminiProvider | OpenAICompatibleProvider:
    client = transport or UrllibTransport()
    if config.kind == "anthropic":
        return AnthropicProvider(config, client)
    if config.kind == "gemini":
        return GeminiProvider(config, client)
    return OpenAICompatibleProvider(config, client)


def make_provider(
    config: ProviderConfig,
    transport: Transport | None = None,
) -> Provider:
    return _make_concrete(config, transport)


def make_turn_provider(
    config: ProviderConfig,
    transport: Transport | None = None,
) -> TurnProvider:
    return _make_concrete(config, transport)


class AnthropicProvider:
    def __init__(self, config: ProviderConfig, transport: Transport) -> None:
        base = (config.base_url or "https://api.anthropic.com/v1").rstrip("/")
        self._url = f"{base}/messages"
        self._config = config
        self._transport = transport


    def turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
    ) -> Completion:
        payload: dict[str, object] = {
            "model": self._config.model,
            "max_tokens": max_output_tokens,
            "temperature": temperature,
            "messages": _anthropic_messages(messages, images),
        }
        if system:
            payload["system"] = system
        if tools:
            payload["tools"] = [
                {
                    "name": tool.name,
                    "description": tool.description,
                    "input_schema": tool.parameters,
                }
                for tool in tools
            ]
        headers = {
            "x-api-key": self._config.api_key.get_secret_value(),
            "anthropic-version": "2023-06-01",
        }
        data = self._transport.post_json(self._url, headers, payload, 180)
        try:
            blocks = cast(list[dict[str, Any]], data["content"])
        except (KeyError, TypeError) as error:
            raise ProviderError(
                "invalid_response", "missing content blocks"
            ) from error
        text_parts: list[str] = []
        calls: list[ToolCallPayload] = []
        for block in blocks:
            if block.get("type") == "text":
                text_parts.append(str(block.get("text") or ""))
            elif block.get("type") == "tool_use":
                calls.append(
                    ToolCallPayload(
                        id=str(block.get("id") or f"call_{len(calls)}"),
                        name=str(block.get("name") or ""),
                        arguments=_json_object(block.get("input")),
                    )
                )
        usage = _anthropic_usage(data.get("usage"))
        finish = data.get("stop_reason")
        return Completion(
            content="".join(text_parts),
            tool_calls=calls,
            usage=usage,
            finish_reason=str(finish) if finish else None,
        )

    def stream_turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
        emit: EmitDelta,
    ) -> Completion:
        # Anthropic streaming needs its own SSE event parser; the complete
        # response is still streamed to the UI as one delta so the caller never
        # branches on provider capability.
        completion = self.turn(
            system, messages, tools, temperature, max_output_tokens, images
        )
        if completion.content:
            emit(completion.content)
        return completion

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


    def turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
    ) -> Completion:
        payload: dict[str, object] = {
            "contents": _gemini_contents(messages, images),
            "generationConfig": {
                "temperature": temperature,
                "maxOutputTokens": max_output_tokens,
            },
        }
        if system:
            payload["systemInstruction"] = {"parts": [{"text": system}]}
        if tools:
            payload["tools"] = [
                {
                    "functionDeclarations": [
                        {
                            "name": tool.name,
                            "description": tool.description,
                            "parameters": tool.parameters,
                        }
                        for tool in tools
                    ]
                }
            ]
        headers = {
            "x-goog-api-key": self._config.api_key.get_secret_value()
        }
        data = self._transport.post_json(self._url, headers, payload, 180)
        try:
            candidates = cast(list[dict[str, Any]], data["candidates"])
            content = cast(dict[str, Any], candidates[0]["content"])
            parts = cast(list[dict[str, Any]], content["parts"])
        except (KeyError, IndexError, TypeError) as error:
            raise ProviderError(
                "invalid_response", "missing candidates[0].content.parts"
            ) from error
        text_parts: list[str] = []
        calls: list[ToolCallPayload] = []
        for part in parts:
            text = part.get("text")
            if isinstance(text, str):
                text_parts.append(text)
            raw_call = part.get("functionCall")
            if isinstance(raw_call, dict):
                raw_call = cast(dict[str, Any], raw_call)
                calls.append(
                    ToolCallPayload(
                        id=f"call_{len(calls)}",
                        name=str(raw_call.get("name") or ""),
                        arguments=_json_object(raw_call.get("args")),
                    )
                )
        usage = _gemini_usage(data.get("usageMetadata"))
        finish = candidates[0].get("finishReason")
        return Completion(
            content="".join(text_parts),
            tool_calls=calls,
            usage=usage,
            finish_reason=str(finish) if finish else None,
        )

    def stream_turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
        emit: EmitDelta,
    ) -> Completion:
        completion = self.turn(
            system, messages, tools, temperature, max_output_tokens, images
        )
        if completion.content:
            emit(completion.content)
        return completion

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


@dataclass
class Completion:
    """Provider-neutral result of one assistant turn."""

    content: str
    tool_calls: list[ToolCallPayload]
    usage: Usage
    finish_reason: str | None = None


class StreamingTransport(Protocol):
    def post_sse(
        self,
        url: str,
        headers: dict[str, str],
        payload: dict[str, object],
        timeout: float,
    ) -> Iterator[str]: ...


EmitDelta = Callable[[str], None]


def _json_object(raw: object) -> dict[str, Any]:
    if isinstance(raw, dict):
        return cast(dict[str, Any], raw)
    if isinstance(raw, str):
        try:
            decoded = json.loads(raw or "{}")
        except json.JSONDecodeError:
            return {}
        if isinstance(decoded, dict):
            return cast(dict[str, Any], decoded)
    return {}


def _usage(
    prompt: int = 0,
    completion: int = 0,
    total: int | None = None,
) -> Usage:
    return Usage(
        prompt_tokens=prompt,
        completion_tokens=completion,
        total_tokens=total if total is not None else prompt + completion,
    )


def _image_parts(image: StoryboardImage) -> dict[str, object]:
    return {"type": "image_url", "image_url": {"url": image.data_url()}}


def _turn_images(
    messages: list[ChatMessage],
    images: list[StoryboardImage],
) -> int | None:
    """Index of the last user message, which carries the review frames."""
    index: int | None = None
    for position, message in enumerate(messages):
        if message.role == "user":
            index = position
    return index


class OpenAICompatibleProvider:
    def __init__(self, config: ProviderConfig, transport: Transport) -> None:
        default_base = (
            "http://localhost:11434/v1"
            if config.kind == "ollama"
            else "https://api.deepseek.com/v1"
            if config.kind == "deepseek"
            else "https://api.openai.com/v1"
        )
        base = (config.base_url or default_base).rstrip("/")
        self._url = f"{base}/chat/completions"
        self._config = config
        self._transport = transport

    def _headers(self) -> dict[str, str]:
        key = self._config.api_key.get_secret_value().strip()
        if not key:
            return {}
        return {"Authorization": f"Bearer {key}"}

    def complete(
        self,
        system: str,
        user: str,
        images: list[StoryboardImage],
    ) -> str:
        completion = self.turn(
            system=system,
            messages=[ChatMessage(role="user", content=user)],
            tools=[],
            temperature=0.4,
            max_output_tokens=2000,
            images=images if self._config.include_images else [],
        )
        return completion.content

    def turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
    ) -> Completion:
        payload = self._payload(
            system, messages, tools, temperature, max_output_tokens, images
        )
        data = self._transport.post_json(self._url, self._headers(), payload, 180)
        return self._parse(data, used_images=bool(images))

    def stream_turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
        emit: EmitDelta,
    ) -> Completion:
        payload = self._payload(
            system, messages, tools, temperature, max_output_tokens, images
        )
        payload["stream"] = True
        payload["stream_options"] = {"include_usage": True}
        headers = self._headers()
        transport = cast(StreamingTransport, self._transport)
        deltas: list[str] = []
        calls: dict[int, dict[str, str]] = {}
        usage = _usage()
        finish_reason: str | None = None
        for line in transport.post_sse(self._url, headers, payload, 180):
            if not line.startswith("data:"):
                continue
            raw = line[len("data:") :].strip()
            if raw == "[DONE]":
                break
            try:
                chunk = json.loads(raw)
            except json.JSONDecodeError:
                continue
            if not isinstance(chunk, dict):
                continue
            chunk = cast(dict[str, Any], chunk)
            usage = _openai_usage(chunk.get("usage")) or usage
            choices = chunk.get("choices")
            if not isinstance(choices, list) or not choices:
                continue
            choice = choices[0]
            if not isinstance(choice, dict):
                continue
            choice = cast(dict[str, Any], choice)
            if choice.get("finish_reason"):
                finish_reason = str(choice["finish_reason"])
            delta = choice.get("delta")
            if not isinstance(delta, dict):
                continue
            delta = cast(dict[str, Any], delta)
            text = delta.get("content")
            if isinstance(text, str) and text:
                deltas.append(text)
                emit(text)
            raw_calls = delta.get("tool_calls")
            if isinstance(raw_calls, list):
                for raw_call in raw_calls:
                    if not isinstance(raw_call, dict):
                        continue
                    raw_call = cast(dict[str, Any], raw_call)
                    index = int(raw_call.get("index", 0))
                    entry = calls.setdefault(
                        index, {"id": "", "name": "", "arguments": ""}
                    )
                    if raw_call.get("id"):
                        entry["id"] = str(raw_call["id"])
                    function = raw_call.get("function")
                    if isinstance(function, dict):
                        function = cast(dict[str, Any], function)
                        if function.get("name"):
                            entry["name"] = str(function["name"])
                        if function.get("arguments"):
                            entry["arguments"] += str(function["arguments"])
        return Completion(
            content="".join(deltas),
            tool_calls=_openai_calls(calls),
            usage=usage,
            finish_reason=finish_reason,
        )

    def _payload(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
    ) -> dict[str, object]:
        payload_messages: list[dict[str, object]] = []
        if system:
            payload_messages.append({"role": "system", "content": system})
        image_index = _turn_images(messages, images) if images else None
        for index, message in enumerate(messages):
            if message.role == "tool":
                entry: dict[str, object] = {
                    "role": "tool",
                    "tool_call_id": message.tool_call_id or "",
                    "content": message.content or "",
                }
                if message.name:
                    entry["name"] = message.name
                payload_messages.append(entry)
                continue
            if message.role == "assistant":
                entry = {"role": "assistant", "content": message.content}
                if message.tool_calls:
                    entry["tool_calls"] = [
                        {
                            "id": call.id,
                            "type": "function",
                            "function": {
                                "name": call.name,
                                "arguments": json.dumps(call.arguments),
                            },
                        }
                        for call in message.tool_calls
                    ]
                payload_messages.append(entry)
                continue
            parts: list[dict[str, object]] = [
                {"type": "text", "text": message.content or ""}
            ]
            if images and index == image_index:
                parts.extend(_image_parts(image) for image in images)
            payload_messages.append({"role": message.role, "content": parts})
        payload: dict[str, object] = {
            "model": self._config.model,
            "messages": payload_messages,
            "temperature": temperature,
            "max_tokens": max_output_tokens,
        }
        if tools:
            payload["tools"] = [
                {
                    "type": "function",
                    "function": {
                        "name": tool.name,
                        "description": tool.description,
                        "parameters": tool.parameters,
                    },
                }
                for tool in tools
            ]
            payload["tool_choice"] = "auto"
        return payload

    def _parse(self, data: dict[str, object], used_images: bool) -> Completion:
        _ = used_images
        try:
            choices = cast(list[dict[str, Any]], data["choices"])
            message = cast(dict[str, Any], choices[0]["message"])
        except (KeyError, IndexError, TypeError) as error:
            raise ProviderError(
                "invalid_response", "missing choices[0].message"
            ) from error
        content = message.get("content")
        text = content if isinstance(content, str) else ""
        calls: list[ToolCallPayload] = []
        raw_calls = message.get("tool_calls")
        if isinstance(raw_calls, list):
            for position, raw_call in enumerate(raw_calls):
                if not isinstance(raw_call, dict):
                    continue
                raw_call = cast(dict[str, Any], raw_call)
                function = raw_call.get("function")
                if not isinstance(function, dict):
                    continue
                function = cast(dict[str, Any], function)
                calls.append(
                    ToolCallPayload(
                        id=str(raw_call.get("id") or f"call_{position}"),
                        name=str(function.get("name") or ""),
                        arguments=_json_object(function.get("arguments")),
                    )
                )
        return Completion(
            content=text,
            tool_calls=calls,
            usage=_openai_usage(data.get("usage")) or _usage(),
            finish_reason=(
                str(choices[0]["finish_reason"])
                if choices[0].get("finish_reason")
                else None
            ),
        )


def _openai_usage(raw: object) -> Usage | None:
    if not isinstance(raw, dict):
        return None
    raw = cast(dict[str, Any], raw)
    return _usage(
        prompt=int(raw.get("prompt_tokens") or 0),
        completion=int(raw.get("completion_tokens") or 0),
        total=raw.get("total_tokens") if isinstance(raw.get("total_tokens"), int) else None,
    )


def _openai_calls(calls: dict[int, dict[str, str]]) -> list[ToolCallPayload]:
    results: list[ToolCallPayload] = []
    for index in sorted(calls):
        entry = calls[index]
        results.append(
            ToolCallPayload(
                id=entry["id"] or f"call_{index}",
                name=entry["name"],
                arguments=_json_object(entry["arguments"]),
            )
        )
    return results


def _anthropic_messages(
    messages: list[ChatMessage],
    images: list[StoryboardImage],
) -> list[dict[str, object]]:
    image_index = _turn_images(messages, images) if images else None
    merged: list[dict[str, object]] = []
    for index, message in enumerate(messages):
        if message.role == "system":
            continue
        role = "assistant" if message.role == "assistant" else "user"
        blocks: list[dict[str, object]] = []
        if message.role == "tool":
            blocks.append(
                {
                    "type": "tool_result",
                    "tool_use_id": message.tool_call_id or "",
                    "content": message.content or "",
                }
            )
        elif message.role == "assistant":
            if message.content:
                blocks.append({"type": "text", "text": message.content})
            for call in message.tool_calls:
                blocks.append(
                    {
                        "type": "tool_use",
                        "id": call.id,
                        "name": call.name,
                        "input": call.arguments,
                    }
                )
        else:
            if message.content:
                blocks.append({"type": "text", "text": message.content})
            if images and index == image_index:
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
        if merged and merged[-1]["role"] == role:
            content = cast(list[dict[str, object]], merged[-1]["content"])
            content.extend(blocks)
        else:
            merged.append({"role": role, "content": blocks})
    return merged


def _anthropic_usage(raw: object) -> Usage:
    if not isinstance(raw, dict):
        return _usage()
    raw = cast(dict[str, Any], raw)
    return _usage(
        prompt=int(raw.get("input_tokens") or 0),
        completion=int(raw.get("output_tokens") or 0),
    )


def _gemini_contents(
    messages: list[ChatMessage],
    images: list[StoryboardImage],
) -> list[dict[str, object]]:
    image_index = _turn_images(messages, images) if images else None
    merged: list[dict[str, object]] = []
    for index, message in enumerate(messages):
        role = "model" if message.role == "assistant" else "user"
        parts: list[dict[str, object]] = []
        if message.role == "tool":
            parts.append(
                {
                    "functionResponse": {
                        "name": message.name or "tool",
                        "response": {"content": message.content or ""},
                    }
                }
            )
        elif message.role == "assistant":
            if message.content:
                parts.append({"text": message.content})
            for call in message.tool_calls:
                parts.append(
                    {
                        "functionCall": {
                            "name": call.name,
                            "args": call.arguments,
                        }
                    }
                )
        else:
            if message.content:
                parts.append({"text": message.content})
            if images and index == image_index:
                parts.extend(
                    {
                        "inline_data": {
                            "mime_type": image.media_type,
                            "data": image.base64_data(),
                        }
                    }
                    for image in images
                )
        if merged and merged[-1]["role"] == role:
            content = cast(list[dict[str, object]], merged[-1]["parts"])
            content.extend(parts)
        else:
            merged.append({"role": role, "parts": parts})
    return merged


def _gemini_usage(raw: object) -> Usage:
    if not isinstance(raw, dict):
        return _usage()
    raw = cast(dict[str, Any], raw)
    return _usage(
        prompt=int(raw.get("promptTokenCount") or 0),
        completion=int(raw.get("candidatesTokenCount") or 0),
        total=raw.get("totalTokenCount")
        if isinstance(raw.get("totalTokenCount"), int)
        else None,
    )
