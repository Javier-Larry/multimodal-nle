import re
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
SCHEMA = REPO_ROOT / "docs" / "spec" / "agent-tools.yaml"
PROMPT = REPO_ROOT / "services" / "agent" / "prompts" / "system.md"


def schema_tool_names() -> list[str]:
    text = SCHEMA.read_text(encoding="utf-8")
    body = text.split("\ntools:\n", 1)[1].split("\nplan:\n", 1)[0]
    return re.findall(r"^  ([a-z_]+):$", body, re.M)


def test_prompt_lists_every_schema_tool() -> None:
    prompt = PROMPT.read_text(encoding="utf-8")
    tools = schema_tool_names()
    assert len(tools) == 26
    missing = [tool for tool in tools if tool not in prompt]
    assert missing == []


def test_prompt_covers_versioning_and_rollback() -> None:
    prompt = PROMPT.read_text(encoding="utf-8")
    assert "expected_timeline_version" in prompt
    assert "version_conflict" in prompt
    assert "rolled back" in prompt
    assert "untrusted" in prompt
