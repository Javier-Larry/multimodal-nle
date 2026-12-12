"""Local model wrappers: faster-whisper for speech, SigLIP2 for images."""

from __future__ import annotations

from pathlib import Path
from typing import Any

import numpy as np
from numpy.typing import NDArray
from PIL import Image

from .protocol import TranscriptSegment, Word

FloatArray = NDArray[np.float32]


class ModelError(Exception):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


class WhisperEngine:
    model_name = "small"

    def __init__(self, cache_dir: Path) -> None:
        self._cache_dir = cache_dir
        self._model: Any | None = None

    def transcribe(
        self, audio: np.ndarray, language: str | None = None
    ) -> list[TranscriptSegment]:
        if audio.size < 16_000:
            return []
        model = self._ensure_model()
        segments, _info = model.transcribe(
            audio,
            language=language,
            beam_size=5,
            vad_filter=True,
            word_timestamps=True,
            condition_on_previous_text=True,
        )
        results: list[TranscriptSegment] = []
        for segment in segments:
            text = str(segment.text).strip()
            if not text:
                continue
            words = [
                Word(
                    start=float(word.start),
                    end=float(word.end),
                    text=str(word.word).strip(),
                )
                for word in (segment.words or [])
            ]
            results.append(
                TranscriptSegment(
                    start=float(segment.start),
                    end=float(segment.end),
                    text=text,
                    words=words,
                )
            )
        return results

    def _ensure_model(self) -> Any:
        if self._model is None:
            from faster_whisper import WhisperModel

            cache = self._cache_dir / "whisper"
            cache.mkdir(parents=True, exist_ok=True)
            self._model = WhisperModel(
                self.model_name,
                device="cpu",
                compute_type="int8",
                download_root=str(cache),
            )
        return self._model


class ChineseClipEngine:
    """Chinese-CLIP ViT-B/16: strong Chinese text/image retrieval.

    The checkpoint is pinned to a complete snapshot revision. The first run
    loads it from the repo cache; a fresh machine downloads it from the mirror.
    """

    model_name = "OFA-Sys/chinese-clip-vit-base-patch16"
    revision = "36e679e65c2a2fead755ae21162091293ad37834"
    text_max_length = 52

    def __init__(self, cache_dir: Path) -> None:
        self._cache_dir = cache_dir
        self._model: Any | None = None
        self._processor: Any | None = None

    def image_embedding(self, image: Image.Image) -> FloatArray:
        import torch

        model, processor = self._ensure()
        inputs = processor(images=[image], return_tensors="pt")
        with torch.inference_mode():
            features = model.get_image_features(**inputs)
        vector = features[0].detach().cpu().numpy()
        return _normalize(np.asarray(vector, dtype=np.float32))

    def text_embedding(self, text: str) -> FloatArray:
        import torch

        model, processor = self._ensure()
        inputs = processor(
            text=[text],
            padding=True,
            truncation=True,
            max_length=self.text_max_length,
            return_tensors="pt",
        )
        with torch.inference_mode():
            features = model.get_text_features(**inputs)
        vector = features[0].detach().cpu().numpy()
        return _normalize(np.asarray(vector, dtype=np.float32))

    def _ensure(self) -> tuple[Any, Any]:
        if self._model is None or self._processor is None:

            cache = self._cache_dir / "chinese-clip"
            cache.mkdir(parents=True, exist_ok=True)
            self._processor = self._load_processor(cache)
            self._model = self._load_model(cache)
            self._model.eval()
        return self._model, self._processor

    def _load_model(self, cache: Path) -> Any:
        from transformers import ChineseCLIPModel

        try:
            return ChineseCLIPModel.from_pretrained(
                self.model_name,
                cache_dir=str(cache),
                revision=self.revision,
                local_files_only=True,
            )
        except OSError:
            return ChineseCLIPModel.from_pretrained(
                self.model_name,
                cache_dir=str(cache),
                revision=self.revision,
            )

    def _load_processor(self, cache: Path) -> Any:
        from transformers import ChineseCLIPProcessor

        try:
            return ChineseCLIPProcessor.from_pretrained(
                self.model_name,
                cache_dir=str(cache),
                revision=self.revision,
                local_files_only=True,
            )
        except OSError:
            return ChineseCLIPProcessor.from_pretrained(
                self.model_name,
                cache_dir=str(cache),
                revision=self.revision,
            )


def _normalize(vector: FloatArray) -> FloatArray:
    norm = float(np.linalg.norm(vector))
    if norm <= 0:
        raise ModelError("embedding_failed", "model returned a zero embedding")
    return (vector / norm).astype(np.float32)
