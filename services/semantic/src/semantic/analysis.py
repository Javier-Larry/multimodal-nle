"""Asset analysis: transcription, shot detection, and visual embeddings."""

from __future__ import annotations

import hashlib
import json
from dataclasses import dataclass
from pathlib import Path
from typing import Protocol

import numpy as np
from PIL import Image
from pydantic import BaseModel, ValidationError

from .media import (
    FloatArray,
    MediaError,
    SceneSlice,
    decode_audio,
    detect_scenes,
    file_fingerprint,
    is_image,
    probe_duration,
    representative_frame,
)
from .models import ChineseClipEngine, ModelError, WhisperEngine
from .protocol import AnalyzeAssetRequest, Scene, TranscriptSegment


class AnalysisError(Exception):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass(frozen=True)
class AssetAnalysis:
    asset_id: str
    path: str
    duration: float
    transcript: list[TranscriptSegment]
    scenes: list[SceneSlice]
    embeddings: FloatArray | None
    whisper_model: str | None
    embed_model: str | None


class AnalyzerProtocol(Protocol):
    def analyze(self, request: AnalyzeAssetRequest) -> AssetAnalysis: ...

    def text_embedding(self, text: str) -> FloatArray: ...


class CachedAnalysis(BaseModel):
    fingerprint: str
    path: str
    duration: float
    transcript: list[TranscriptSegment] = []
    scenes: list[Scene] = []
    whisper_model: str | None = None
    embed_model: str | None = None


class Analyzer:
    """Runs Whisper and SigLIP2, caching results by file fingerprint.

    A changed file invalidates the transcript and the embeddings; the cache is
    only an optimisation and never the source of truth.
    """

    def __init__(
        self,
        whisper: WhisperEngine,
        siglip: ChineseClipEngine,
        cache_dir: Path,
    ) -> None:
        self._whisper = whisper
        self._siglip = siglip
        self._cache_dir = cache_dir
        self._analysis_dir = cache_dir / "analysis"
        self._embedding_dir = cache_dir / "embeddings"
        self._analysis_dir.mkdir(parents=True, exist_ok=True)
        self._embedding_dir.mkdir(parents=True, exist_ok=True)

    def analyze(self, request: AnalyzeAssetRequest) -> AssetAnalysis:
        path = Path(request.path)
        if not path.is_absolute():
            raise AnalysisError("invalid_path", "asset path must be absolute")
        if not path.is_file():
            raise AnalysisError("not_found", f"asset not found: {path}")
        fingerprint = file_fingerprint(path)
        if is_image(path):
            return self._analyze_image(request, path, fingerprint)
        cached = self._load_cache(request.asset_id)
        metadata_ok = cached is not None and cached.fingerprint == fingerprint

        duration = cached.duration if metadata_ok and cached is not None else 0.0
        if duration <= 0:
            try:
                duration = probe_duration(path)
            except MediaError as error:
                raise AnalysisError(error.code, error.message) from error
        transcript: list[TranscriptSegment] = (
            list(cached.transcript) if metadata_ok and cached is not None else []
        )
        scenes: list[SceneSlice] = (
            [
                SceneSlice(index=scene.index, start=scene.start, end=scene.end)
                for scene in cached.scenes
            ]
            if metadata_ok and cached is not None
            else []
        )
        whisper_model = (
            cached.whisper_model if metadata_ok and cached is not None else None
        )
        embed_model = (
            cached.embed_model if metadata_ok and cached is not None else None
        )

        if request.transcribe and not transcript:
            try:
                audio = decode_audio(path)
                transcript = self._whisper.transcribe(audio)
            except (MediaError, ModelError) as error:
                raise AnalysisError(error.code, error.message) from error
            whisper_model = self._whisper.model_name

        if request.embed and not scenes:
            try:
                scenes = detect_scenes(path)
            except MediaError as error:
                raise AnalysisError(error.code, error.message) from error

        embeddings: FloatArray | None = None
        if scenes and (request.embed or self._has_embeddings(request.asset_id, fingerprint, len(scenes))):
            embeddings = self._embeddings(
                asset_id=request.asset_id,
                fingerprint=fingerprint,
                scenes=scenes,
                path=path,
            )
            embed_model = self._siglip.model_name

        cached_result = CachedAnalysis(
            fingerprint=fingerprint,
            path=str(path),
            duration=duration,
            transcript=transcript,
            scenes=[
                Scene(index=scene.index, start=scene.start, end=scene.end)
                for scene in scenes
            ],
            whisper_model=whisper_model,
            embed_model=embed_model,
        )
        self._save_cache(cached_result, request.asset_id)
        return AssetAnalysis(
            asset_id=request.asset_id,
            path=str(path),
            duration=duration,
            transcript=transcript,
            scenes=scenes,
            embeddings=embeddings,
            whisper_model=whisper_model,
            embed_model=embed_model,
        )

    def _analyze_image(
        self,
        request: AnalyzeAssetRequest,
        path: Path,
        fingerprint: str,
    ) -> AssetAnalysis:
        duration = 10.0
        scenes = [SceneSlice(index=0, start=0.0, end=duration)]
        embeddings: FloatArray | None = None
        embed_model: str | None = None
        if request.embed:
            try:
                with Image.open(path) as source:
                    image = source.convert("RGB")
                    image.thumbnail((640, 640))
                    vector = self._siglip.image_embedding(image)
            except (OSError, ModelError) as error:
                code = error.code if isinstance(error, ModelError) else "unreadable"
                raise AnalysisError(code, str(error)) from error
            embeddings = np.stack([vector]).astype(np.float32)
            embed_model = self._siglip.model_name
        self._save_cache(
            CachedAnalysis(
                fingerprint=fingerprint,
                path=str(path),
                duration=duration,
                transcript=[],
                scenes=[Scene(index=0, start=0.0, end=duration)],
                whisper_model=None,
                embed_model=embed_model,
            ),
            request.asset_id,
        )
        return AssetAnalysis(
            asset_id=request.asset_id,
            path=str(path),
            duration=duration,
            transcript=[],
            scenes=scenes,
            embeddings=embeddings,
            whisper_model=None,
            embed_model=embed_model,
        )

    def text_embedding(self, text: str) -> FloatArray:
        try:
            return self._siglip.text_embedding(text)
        except ModelError as error:
            raise AnalysisError(error.code, error.message) from error

    # MARK: - Embeddings

    def _embeddings(
        self,
        asset_id: str,
        fingerprint: str,
        scenes: list[SceneSlice],
        path: Path,
    ) -> FloatArray:
        stored = self._load_embeddings(asset_id, fingerprint, len(scenes))
        if stored is not None:
            return stored
        vectors: list[FloatArray] = []
        for scene in scenes:
            midpoint = (scene.start + scene.end) / 2
            try:
                frame = representative_frame(path, midpoint)
                vectors.append(self._siglip.image_embedding(frame))
            except (MediaError, ModelError) as error:
                raise AnalysisError(error.code, error.message) from error
        matrix = np.stack(vectors).astype(np.float32)
        self._save_embeddings(asset_id, fingerprint, matrix)
        return matrix

    def _embedding_path(self, asset_id: str) -> Path:
        digest = hashlib.sha1(asset_id.encode("utf-8")).hexdigest()[:16]
        return self._embedding_dir / f"{digest}.npz"

    def _has_embeddings(
        self, asset_id: str, fingerprint: str, count: int
    ) -> bool:
        return self._load_embeddings(asset_id, fingerprint, count) is not None

    def _load_embeddings(
        self, asset_id: str, fingerprint: str, count: int
    ) -> FloatArray | None:
        path = self._embedding_path(asset_id)
        if not path.is_file():
            return None
        try:
            with np.load(path) as archive:
                stored_fingerprint = str(archive["fingerprint"][0])
                vectors = np.asarray(archive["vectors"], dtype=np.float32)
        except (OSError, ValueError, KeyError):
            return None
        if stored_fingerprint != fingerprint or vectors.shape[0] != count:
            return None
        return vectors

    def _save_embeddings(
        self, asset_id: str, fingerprint: str, vectors: FloatArray
    ) -> None:
        np.savez(
            self._embedding_path(asset_id),
            fingerprint=np.array([fingerprint]),
            vectors=vectors,
        )

    # MARK: - Metadata cache

    def _cache_path(self, asset_id: str) -> Path:
        digest = hashlib.sha1(asset_id.encode("utf-8")).hexdigest()[:16]
        return self._analysis_dir / f"{digest}.json"

    def _load_cache(self, asset_id: str) -> CachedAnalysis | None:
        path = self._cache_path(asset_id)
        try:
            return CachedAnalysis.model_validate_json(path.read_text("utf-8"))
        except (OSError, ValidationError):
            return None

    def _save_cache(self, cached: CachedAnalysis, asset_id: str) -> None:
        path = self._cache_path(asset_id)
        _ = path.write_text(
            json.dumps(cached.model_dump(), ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
