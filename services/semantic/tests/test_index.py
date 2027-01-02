from pathlib import Path

import numpy as np

from semantic.index import EmbeddingIndex
from semantic.media import SceneSlice


def _vector(x: float, y: float, z: float) -> np.ndarray:
    return np.array([x, y, z], dtype=np.float32)


def test_search_ranks_by_cosine_and_excludes_assets() -> None:
    index = EmbeddingIndex()
    index.add(
        "a",
        [SceneSlice(0, 0.0, 2.0), SceneSlice(1, 2.0, 4.0)],
        np.stack([_vector(1, 0, 0), _vector(0, 1, 0)]),
    )
    index.add(
        "b",
        [SceneSlice(0, 0.0, 3.0)],
        np.stack([_vector(0.9, 0.1, 0)]),
    )
    assert index.asset_count == 2
    assert index.scene_count == 3

    matches = index.search(_vector(1, 0, 0), top_k=3, exclude_asset_ids=set())
    assert [match.asset_id for match in matches] == ["a", "b", "a"]
    assert matches[0].scene_index == 0
    assert matches[0].score > matches[1].score

    filtered = index.search(
        _vector(1, 0, 0), top_k=3, exclude_asset_ids={"a"}
    )
    assert [match.asset_id for match in filtered] == ["b"]


def test_readding_an_asset_replaces_its_scenes() -> None:
    index = EmbeddingIndex()
    index.add("a", [SceneSlice(0, 0.0, 1.0)], np.stack([_vector(1, 0, 0)]))
    index.add(
        "a",
        [SceneSlice(0, 0.0, 2.0), SceneSlice(1, 2.0, 4.0)],
        np.stack([_vector(1, 0, 0), _vector(0, 1, 0)]),
    )
    assert index.asset_count == 1
    assert index.scene_count == 2


def test_empty_index_returns_nothing() -> None:
    assert EmbeddingIndex().search(_vector(1, 0, 0), top_k=5, exclude_asset_ids=set()) == []


def test_index_survives_a_sidecar_restart(tmp_path: Path) -> None:
    cache = tmp_path / "semantic"
    first = EmbeddingIndex(cache_dir=cache)
    first.add(
        "a",
        [SceneSlice(0, 0.0, 2.0), SceneSlice(1, 2.0, 4.0)],
        np.stack([_vector(1, 0, 0), _vector(0, 1, 0)]),
    )
    first.add("b", [SceneSlice(0, 0.0, 3.0)], np.stack([_vector(0.9, 0.1, 0)]))

    second = EmbeddingIndex(cache_dir=cache)
    assert second.asset_count == 2
    assert second.scene_count == 3
    matches = second.search(_vector(1, 0, 0), top_k=3, exclude_asset_ids=set())
    assert [match.asset_id for match in matches] == ["a", "b", "a"]
    assert matches[0].start == 0.0
    assert matches[0].end == 2.0


def test_corrupt_persisted_index_is_ignored(tmp_path: Path) -> None:
    cache = tmp_path / "semantic"
    cache.mkdir()
    (cache / "embedding-index.json").write_text("{not json", encoding="utf-8")
    (cache / "embedding-index.npz").write_bytes(b"broken")
    index = EmbeddingIndex(cache_dir=cache)
    assert index.scene_count == 0
