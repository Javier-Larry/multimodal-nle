import json
from pathlib import Path
from typing import Any, cast

from agent_service.planning import Planner
from agent_service.protocol import (
    ChatMessage,
    CheckRequest,
    CritiqueRequest,
    FrameRef,
    ProviderConfig,
    ToolCallPayload,
    ToolDefinition,
    TurnRequest,
    Usage,
    parse_request,
)
from agent_service.providers import (
    AnthropicProvider,
    Completion,
    GeminiProvider,
    OpenAICompatibleProvider,
    ProviderError,
    StoryboardImage,
)
from agent_service.service import AgentService


def config(kind: str) -> ProviderConfig:
    return ProviderConfig.model_validate(
        {"kind": kind, "model": "model-1", "api_key": "sk-test"}
    )


def image() -> StoryboardImage:
    return StoryboardImage(label="a", media_type="image/jpeg", data=b"abc")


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


class FakeSSETransport(FakeTransport):
    def __init__(self, response: dict[str, object], lines: list[str]) -> None:
        super().__init__(response)
        self.lines = lines

    def post_sse(
        self,
        url: str,
        headers: dict[str, str],
        payload: dict[str, object],
        timeout: float,
    ) -> Any:
        _ = timeout
        self.calls.append((url, headers, payload))
        return iter(self.lines)


def tool() -> ToolDefinition:
    return ToolDefinition(
        name="ripple_delete",
        description="Delete a range.",
        parameters={
            "type": "object",
            "required": ["range"],
            "properties": {"range": {"type": "object"}},
        },
    )


def test_turn_request_roundtrip() -> None:
    request = TurnRequest(
        method="turn",
        provider=config("openai"),
        messages=[
            ChatMessage(role="user", content="cut the pause"),
            ChatMessage(
                role="assistant",
                content=None,
                tool_calls=[
                    ToolCallPayload(
                        id="call_1",
                        name="ripple_delete",
                        arguments={"range": {"start": 1, "end": 2}},
                    )
                ],
            ),
            ChatMessage(
                role="tool",
                tool_call_id="call_1",
                name="ripple_delete",
                content='{"ok":true}',
            ),
        ],
        tools=[tool()],
        stream=True,
    )
    parsed = parse_request(request.model_dump_json())
    assert isinstance(parsed, TurnRequest)
    assert parsed.tools[0].name == "ripple_delete"
    assert parsed.messages[1].tool_calls[0].arguments["range"] == {
        "start": 1,
        "end": 2,
    }


def test_openai_turn_payload_and_tool_calls() -> None:
    transport = FakeTransport(
        {
            "choices": [
                {
                    "message": {
                        "content": None,
                        "tool_calls": [
                            {
                                "id": "call_9",
                                "type": "function",
                                "function": {
                                    "name": "ripple_delete",
                                    "arguments": '{"range":{"start":1,"end":2}}',
                                },
                            }
                        ],
                    },
                    "finish_reason": "tool_calls",
                }
            ],
            "usage": {
                "prompt_tokens": 11,
                "completion_tokens": 5,
                "total_tokens": 16,
            },
        }
    )
    provider = OpenAICompatibleProvider(config("openai"), transport)
    completion = provider.turn(
        system="be precise",
        messages=[
            ChatMessage(role="user", content="cut"),
            ChatMessage(
                role="assistant",
                tool_calls=[
                    ToolCallPayload(id="call_1", name="ripple_delete", arguments={})
                ],
            ),
            ChatMessage(
                role="tool", tool_call_id="call_1", name="ripple_delete", content="ok"
            ),
        ],
        tools=[tool()],
        temperature=0.1,
        max_output_tokens=300,
        images=[image()],
    )
    assert completion.content == ""
    assert completion.tool_calls[0].id == "call_9"
    assert completion.tool_calls[0].arguments["range"] == {"start": 1, "end": 2}
    assert completion.usage.total_tokens == 16
    assert completion.finish_reason == "tool_calls"
    payload = transport.calls[0][2]
    assert payload["tool_choice"] == "auto"
    tools = cast(list[dict[str, object]], payload["tools"])
    assert tools[0]["type"] == "function"
    messages = cast(list[dict[str, object]], payload["messages"])
    assert messages[0]["role"] == "system"
    assistant = messages[2]
    calls = cast(list[dict[str, object]], assistant["tool_calls"])
    assert isinstance(calls[0]["function"], dict)
    tool_message = messages[3]
    assert tool_message["tool_call_id"] == "call_1"


def test_openai_stream_accumulates_text_and_tool_arguments() -> None:
    lines = [
        'data: {"choices":[{"delta":{"content":"Cut"}}]}',
        'data: {"choices":[{"delta":{"content":"ting."}}]}',
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1",'
        '"function":{"name":"ripple_delete","arguments":"{\\"range\\":"}}]}}]}',
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,'
        '"function":{"arguments":"{\\"start\\":1,\\"end\\":2}}"}}]},'
        '"finish_reason":"tool_calls"}]}',
        'data: {"choices":[],"usage":{"prompt_tokens":3,"completion_tokens":4,'
        '"total_tokens":7}}',
        "data: [DONE]",
    ]
    transport = FakeSSETransport({}, lines)
    provider = OpenAICompatibleProvider(config("openai"), transport)
    deltas: list[str] = []
    completion = provider.stream_turn(
        system=None,
        messages=[ChatMessage(role="user", content="cut")],
        tools=[tool()],
        temperature=0.4,
        max_output_tokens=300,
        images=[],
        emit=deltas.append,
    )
    assert deltas == ["Cut", "ting."]
    assert completion.content == "Cutting."
    assert completion.tool_calls[0].name == "ripple_delete"
    assert completion.tool_calls[0].arguments == {"range": {"start": 1, "end": 2}}
    assert completion.usage.total_tokens == 7
    payload = transport.calls[0][2]
    assert payload["stream"] is True
    assert payload["stream_options"] == {"include_usage": True}


def test_anthropic_turn_translates_tool_use_and_results() -> None:
    transport = FakeTransport(
        {
            "content": [
                {"type": "text", "text": "I will cut."},
                {
                    "type": "tool_use",
                    "id": "toolu_1",
                    "name": "ripple_delete",
                    "input": {"range": {"start": 1, "end": 2}},
                },
            ],
            "usage": {"input_tokens": 9, "output_tokens": 4},
            "stop_reason": "tool_use",
        }
    )
    provider = AnthropicProvider(config("anthropic"), transport)
    completion = provider.turn(
        system="be precise",
        messages=[
            ChatMessage(role="user", content="cut"),
            ChatMessage(
                role="assistant",
                tool_calls=[
                    ToolCallPayload(id="toolu_1", name="ripple_delete", arguments={})
                ],
            ),
            ChatMessage(
                role="tool", tool_call_id="toolu_1", name="ripple_delete", content="ok"
            ),
        ],
        tools=[tool()],
        temperature=0.2,
        max_output_tokens=500,
        images=[image()],
    )
    assert completion.content == "I will cut."
    assert completion.tool_calls[0].arguments["range"] == {"start": 1, "end": 2}
    assert completion.usage.prompt_tokens == 9
    payload = transport.calls[0][2]
    tools = cast(list[dict[str, object]], payload["tools"])
    assert tools[0]["input_schema"] == tool().parameters
    messages = cast(list[dict[str, object]], payload["messages"])
    assistant = messages[1]
    blocks = cast(list[dict[str, object]], assistant["content"])
    assert any(block["type"] == "tool_use" for block in blocks)
    results = cast(list[dict[str, object]], messages[2]["content"])
    assert results[0]["type"] == "tool_result"


def test_gemini_turn_translates_function_calls() -> None:
    transport = FakeTransport(
        {
            "candidates": [
                {
                    "content": {
                        "parts": [
                            {"text": "Cutting."},
                            {
                                "functionCall": {
                                    "name": "ripple_delete",
                                    "args": {"range": {"start": 1, "end": 2}},
                                }
                            },
                        ]
                    },
                    "finishReason": "STOP",
                }
            ],
            "usageMetadata": {
                "promptTokenCount": 6,
                "candidatesTokenCount": 2,
                "totalTokenCount": 8,
            },
        }
    )
    provider = GeminiProvider(config("gemini"), transport)
    completion = provider.turn(
        system="be precise",
        messages=[
            ChatMessage(role="user", content="cut"),
            ChatMessage(
                role="assistant",
                tool_calls=[
                    ToolCallPayload(id="call_0", name="ripple_delete", arguments={})
                ],
            ),
            ChatMessage(
                role="tool", tool_call_id="call_0", name="ripple_delete", content="ok"
            ),
        ],
        tools=[tool()],
        temperature=0.2,
        max_output_tokens=500,
        images=[image()],
    )
    assert completion.content == "Cutting."
    assert completion.tool_calls[0].name == "ripple_delete"
    assert completion.tool_calls[0].arguments["range"] == {"start": 1, "end": 2}
    assert completion.usage.total_tokens == 8
    payload = transport.calls[0][2]
    tools = cast(list[dict[str, object]], payload["tools"])
    declarations = cast(list[dict[str, object]], tools[0]["functionDeclarations"])
    assert declarations[0]["name"] == "ripple_delete"
    contents = cast(list[dict[str, object]], payload["contents"])
    assert contents[1]["role"] == "model"
    assert "functionResponse" in cast(list[dict[str, object]], contents[2]["parts"])[0]


class FakeProvider:
    def __init__(self, completion: Completion) -> None:
        self.completion = completion
        self.last_messages: list[ChatMessage] = []
        self.last_images: list[StoryboardImage] = []
        self.failure: ProviderError | None = None

    def complete(self, system: str, user: str, images: list[StoryboardImage]) -> str:
        _ = (system, user, images)
        return self.completion.content

    def turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
    ) -> Completion:
        _ = (system, tools, temperature, max_output_tokens)
        self.last_messages = messages
        self.last_images = images
        if self.failure:
            raise self.failure
        return self.completion

    def stream_turn(
        self,
        system: str | None,
        messages: list[ChatMessage],
        tools: list[ToolDefinition],
        temperature: float,
        max_output_tokens: int,
        images: list[StoryboardImage],
        emit: Any,
    ) -> Completion:
        _ = (system, tools, temperature, max_output_tokens, images)
        self.last_messages = messages
        if self.failure:
            raise self.failure
        for chunk in ("Cut", "ting."):
            emit(chunk)
        return self.completion


def service(provider: FakeProvider) -> AgentService:
    return AgentService(
        planner=Planner(),
        version="test",
        provider_factory=lambda _config: provider,
    )


def test_service_turn_returns_message_and_usage() -> None:
    provider = FakeProvider(
        Completion(
            content="Done.",
            tool_calls=[],
            usage=Usage(prompt_tokens=2, completion_tokens=3, total_tokens=5),
            finish_reason="stop",
        )
    )
    request = TurnRequest(
        method="turn",
        provider=config("openai"),
        messages=[ChatMessage(role="user", content="hello")],
    )
    response, shutdown = service(provider).handle(request)
    assert not shutdown
    assert response.ok
    assert response.result
    result = response.result
    assert result["message"]["content"] == "Done."
    assert result["usage"]["total_tokens"] == 5
    assert result["provider"] == "openai"


def test_stream_turn_emits_deltas_then_done() -> None:
    provider = FakeProvider(
        Completion(
            content="Cuttering.",
            tool_calls=[
                ToolCallPayload(id="call_1", name="ripple_delete", arguments={})
            ],
            usage=Usage(prompt_tokens=1, completion_tokens=2, total_tokens=3),
        )
    )
    request = TurnRequest(
        method="turn",
        provider=config("openai"),
        messages=[ChatMessage(role="user", content="hello")],
        stream=True,
    )
    events: list[dict[str, object]] = []
    service(provider).stream_turn(request, events.append)
    assert [event["event"] for event in events] == ["text_delta", "text_delta", "done"]
    assert [event.get("text") for event in events[:2]] == ["Cut", "ting."]
    done = cast(dict[str, object], events[-1]["result"])
    message = cast(dict[str, object], done["message"])
    assert message["tool_calls"]


def test_stream_turn_reports_provider_error() -> None:
    provider = FakeProvider(Completion(content="", tool_calls=[], usage=Usage()))
    provider.failure = ProviderError("network_error", "offline")
    request = TurnRequest(
        method="turn",
        provider=config("openai"),
        messages=[ChatMessage(role="user", content="hello")],
        stream=True,
    )
    events: list[dict[str, object]] = []
    service(provider).stream_turn(request, events.append)
    assert len(events) == 1
    assert events[0]["event"] == "error"
    error = cast(dict[str, object], events[0]["error"])
    assert error["code"] == "network_error"


def test_critique_reads_frames_and_parses_verdict(tmp_path: Path) -> None:
    frame = tmp_path / "frame-01.jpg"
    frame.write_bytes(b"fake-jpeg")
    provider = FakeProvider(
        Completion(
            content=json.dumps(
                {
                    "verdict": "revise",
                    "score": 61,
                    "issues": ["frame-01 is underexposed"],
                    "suggestions": ["lift shadows by 0.3"],
                }
            ),
            tool_calls=[],
            usage=Usage(prompt_tokens=10, completion_tokens=5, total_tokens=15),
        )
    )
    request = CritiqueRequest(
        method="critique",
        provider=config("openai"),
        rubric="exposure and continuity",
        frames=[FrameRef(path=str(frame), label="frame-01")],
    )
    response, _ = service(provider).handle(request)
    assert response.ok
    assert response.result
    assert response.result["verdict"] == "revise"
    assert response.result["score"] == 61
    assert response.result["usage"]["total_tokens"] == 15
    assert len(provider.last_images) == 1
    assert provider.last_images[0].label == "frame-01"


def test_critique_rejects_missing_frame(tmp_path: Path) -> None:
    request = CritiqueRequest(
        method="critique",
        provider=config("openai"),
        rubric="exposure",
        frames=[FrameRef(path=str(tmp_path / "missing.jpg"))],
    )
    response, _ = service(FakeProvider(Completion(content="{}", tool_calls=[], usage=Usage()))).handle(
        request
    )
    assert not response.ok
    assert response.error
    assert response.error.code == "invalid_argument"


def test_check_makes_one_minimal_request() -> None:
    provider = FakeProvider(
        Completion(
            content="OK",
            tool_calls=[],
            usage=Usage(prompt_tokens=1, completion_tokens=1, total_tokens=2),
            finish_reason="stop",
        )
    )
    request = CheckRequest(method="check", provider=config("deepseek"))
    assert isinstance(parse_request(request.model_dump_json()), CheckRequest)
    response, shutdown = service(provider).handle(request)
    assert not shutdown
    assert response.ok
    assert response.result == {"model": "model-1"}
    assert provider.last_messages == [
        ChatMessage(role="user", content="Reply with OK.")
    ]
    assert provider.last_images == []


def test_check_surfaces_a_rejected_key() -> None:
    provider = FakeProvider(
        Completion(content="", tool_calls=[], usage=Usage())
    )
    provider.failure = ProviderError(
        "invalid_api_key", "DeepSeek API key 无效或已过期，请检查后重试。"
    )
    request = CheckRequest(method="check", provider=config("deepseek"))
    response, _ = service(provider).handle(request)
    assert not response.ok
    assert response.error
    assert response.error.code == "invalid_api_key"
