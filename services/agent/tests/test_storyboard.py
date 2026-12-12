from agent_service.protocol import MediaEntry
from agent_service.storyboard import extract_storyboard


def entry(path: str, scenes: list[float]) -> MediaEntry:
    return MediaEntry(
        asset_id="a",
        path=path,
        duration_seconds=10,
        scene_times=scenes,
    )


def test_zero_frames_request_returns_nothing() -> None:
    assert extract_storyboard([entry("/tmp/missing.mov", [1.0])], 0) == []


def test_missing_file_is_skipped() -> None:
    assert extract_storyboard([entry("/tmp/missing-xyz.mov", [1.0])], 2) == []


def test_no_entries_returns_nothing() -> None:
    assert extract_storyboard([], 4) == []
