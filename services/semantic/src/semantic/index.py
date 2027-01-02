"""In-memory visual embedding index (JSON/npz cache, brute-force cosine)."""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from .media import FloatArray, SceneSlice


@dataclass(frozen=True)
class ScoredScene:
    asset_id: str
    scene_index: int
    start: float
    end: float
    score: float


@dataclass(frozen=True)
class _Entry:
    asset_id: str
    scene: SceneSlice
    vector: FloatArray


class EmbeddingIndex:
    """Cosine similarity over normalized SigLIP2 vectors.

    Brute force is intentional at v0 scale: a few thousand scenes fit in memory
    and the sidecar stays free of a database process.
    """

    def __init__(self, cache_dir: Path | None = None) -> None:
        self._cache_dir = cache_dir
        self._entries: list[_Entry] = []
        self._matrix: FloatArray | None = None
        if cache_dir is not None:
            self._load()

    @property
    def asset_count(self) -> int:
        return len({entry.asset_id for entry in self._entries})

    @property
    def scene_count(self) -> int:
        return len(self._entries)

    def add(
        self,
        asset_id: str,
        scenes: list[SceneSlice],
        embeddings: FloatArray,
    ) -> None:
        if embeddings.shape[0] != len(scenes):
            raise ValueError("embedding count does not match scene count")
        self._entries = [
            entry for entry in self._entries if entry.asset_id != asset_id
        ]
        for scene, vector in zip(scenes, embeddings, strict=True):
            self._entries.append(
                _Entry(asset_id=asset_id, scene=scene, vector=vector)
            )
        self._rebuild()
        self._save()

    def search(
        self,
        vector: FloatArray,
        top_k: int,
        exclude_asset_ids: set[str],
    ) -> list[ScoredScene]:
        if self._matrix is None or not self._entries or top_k <= 0:
            return []
        scores = self._matrix @ vector.astype(np.float32)
        order = np.argsort(-scores)
        matches: list[ScoredScene] = []
        for raw_index in order:
            index = int(raw_index)
            entry = self._entries[index]
            if entry.asset_id in exclude_asset_ids:
                continue
            matches.append(
                ScoredScene(
                    asset_id=entry.asset_id,
                    scene_index=entry.scene.index,
                    start=entry.scene.start,
                    end=entry.scene.end,
                    score=float(scores[index]),
                )
            )
            if len(matches) >= top_k:
                break
        return matches

    def _rebuild(self) -> None:
        if not self._entries:
            self._matrix = None
            return
        self._matrix = np.stack(
            [entry.vector for entry in self._entries]
        ).astype(np.float32)

    def _meta_path(self) -> Path:
        if self._cache_dir is None:
            raise RuntimeError("index has no cache directory")
        return self._cache_dir / "embedding-index.json"

    def _vectors_path(self) -> Path:
        return self._vectors_for(self._meta_path())

    @staticmethod
    def _vectors_for(meta_path: Path) -> Path:
        return meta_path.with_name("embedding-index.npz")

    def _save(self) -> None:
        if self._cache_dir is None:
            return
        self._cache_dir.mkdir(parents=True, exist_ok=True)
        meta = [
            {
                "row": row,
                "asset_id": entry.asset_id,
                "scene": {
                    "index": entry.scene.index,
                    "start": entry.scene.start,
                    "end": entry.scene.end,
                },
            }
            for row, entry in enumerate(self._entries)
        ]
        meta_path = self._meta_path()
        vectors_path = self._vectors_path()
        meta_tmp = meta_path.with_suffix(".json.tmp")
        vectors_tmp = vectors_path.with_suffix(".npz.tmp")
        try:
            meta_tmp.write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")
            with vectors_tmp.open("wb") as handle:
                if self._entries:
                    np.savez(
                        handle,
                        vectors=np.stack([entry.vector for entry in self._entries]).astype(
                            np.float32
                        ),
                    )
                else:
                    np.savez(handle, vectors=np.empty((0, 0), dtype=np.float32))
            vectors_tmp.replace(vectors_path)
            meta_tmp.replace(meta_path)
        finally:
            meta_tmp.unlink(missing_ok=True)
            vectors_tmp.unlink(missing_ok=True)

    def _load(self) -> None:
        if self._cache_dir is None:
            return
        meta_path = self._meta_path()
        vectors_path = self._vectors_path()
        if not meta_path.is_file() or not vectors_path.is_file():
            return
        try:
            raw = json.loads(meta_path.read_text(encoding="utf-8"))
            with np.load(vectors_path) as archive:
                vectors = np.asarray(archive["vectors"], dtype=np.float32)
            if not isinstance(raw, list):
                return
            entries: list[_Entry] = []
            for item in raw:
                asset_id = str(item["asset_id"])
                row = int(item["row"])
                scene = item["scene"]
                index = int(scene["index"])
                if row < 0 or row >= vectors.shape[0]:
                    return
                entries.append(
                    _Entry(
                        asset_id=asset_id,
                        scene=SceneSlice(
                            index=index,
                            start=float(scene["start"]),
                            end=float(scene["end"]),
                        ),
                        vector=vectors[row],
                    )
                )
        except (OSError, ValueError, KeyError, TypeError, json.JSONDecodeError):
            return
        if len(entries) != vectors.shape[0]:
            return
        self._entries = entries
        self._rebuild()
