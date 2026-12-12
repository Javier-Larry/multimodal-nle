"""In-memory visual embedding index (JSON/npz cache, brute-force cosine)."""

from __future__ import annotations

from dataclasses import dataclass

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

    def __init__(self) -> None:
        self._entries: list[_Entry] = []
        self._matrix: FloatArray | None = None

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
