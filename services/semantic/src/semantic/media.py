"""Media decoding and shot detection with PyAV (no external ffmpeg binary)."""

from __future__ import annotations

import hashlib
from dataclasses import dataclass
from pathlib import Path

import av
import numpy as np
from numpy.typing import NDArray
from PIL import Image

FloatArray = NDArray[np.float32]


IMAGE_SUFFIXES = {".png", ".jpg", ".jpeg", ".heic", ".heif", ".tif", ".tiff", ".webp", ".bmp"}


def is_image(path: Path) -> bool:
    return path.suffix.lower() in IMAGE_SUFFIXES


class MediaError(Exception):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass(frozen=True)
class SceneSlice:
    index: int
    start: float
    end: float


def file_fingerprint(path: Path) -> str:
    stat = path.stat()
    digest = hashlib.sha1()
    digest.update(str(path).encode("utf-8"))
    digest.update(str(stat.st_size).encode("ascii"))
    digest.update(str(stat.st_mtime_ns).encode("ascii"))
    return digest.hexdigest()


def probe_duration(path: Path) -> float:
    try:
        with av.open(str(path)) as container:
            if container.duration is not None:
                return float(container.duration) / 1_000_000.0
            if container.streams.video:
                video_stream = container.streams.video[0]
                if video_stream.duration is not None:
                    return float(video_stream.duration * video_stream.time_base)
            if container.streams.audio:
                audio_stream = container.streams.audio[0]
                if audio_stream.duration is not None:
                    return float(audio_stream.duration * audio_stream.time_base)
    except (av.error.FFmpegError, OSError) as error:
        raise MediaError("unreadable", f"cannot probe {path}: {error}") from error
    return 0.0


def decode_audio(path: Path, sample_rate: int = 16_000) -> FloatArray:
    """Decode any audio stream to mono float32 at 16 kHz for Whisper."""
    try:
        with av.open(str(path)) as container:
            if not container.streams.audio:
                raise MediaError("no_audio", f"{path} has no audio track")
            stream = container.streams.audio[0]
            resampler = av.AudioResampler(
                format="flt", layout="mono", rate=sample_rate
            )
            chunks: list[FloatArray] = []
            for frame in container.decode(stream):
                for resampled in resampler.resample(frame):
                    array = np.asarray(
                        resampled.to_ndarray(), dtype=np.float32
                    ).reshape(-1)
                    chunks.append(array)
    except MediaError:
        raise
    except (av.error.FFmpegError, OSError) as error:
        raise MediaError("unreadable", f"cannot decode audio {path}: {error}") from error
    if not chunks:
        return np.zeros(0, dtype=np.float32)
    return np.concatenate(chunks)


def detect_scenes(
    path: Path,
    sample_interval: float = 0.5,
    cut_threshold: float = 0.35,
    max_scene: float = 8.0,
    min_scene: float = 0.35,
) -> list[SceneSlice]:
    """Split a video into shots by colour-histogram distance.

    The threshold is deliberately conservative: over-splitting is cheap for
    B-roll retrieval, while merging two shots loses visual meaning.
    """
    duration = probe_duration(path)
    if duration <= 0:
        return []
    samples: list[tuple[float, FloatArray]] = []
    try:
        with av.open(str(path)) as container:
            stream = container.streams.video[0]
            next_sample = 0.0
            for frame in container.decode(stream):
                if frame.pts is None:
                    continue
                frame_time = float(frame.pts * frame.time_base)
                if frame_time < next_sample:
                    continue
                image = frame.to_image()  # type: ignore[no-untyped-call]
                image = image.convert("RGB").resize((48, 27))
                samples.append(
                    (frame_time, _histogram(np.asarray(image, dtype=np.float32)))
                )
                next_sample = frame_time + sample_interval
    except (av.error.FFmpegError, OSError) as error:
        raise MediaError("unreadable", f"cannot scan video {path}: {error}") from error
    if not samples:
        return []

    boundaries: list[tuple[float, float]] = []
    scene_start = 0.0
    previous = samples[0][1]
    for frame_time, histogram in samples[1:]:
        changed = _histogram_distance(previous, histogram) > cut_threshold
        too_long = (frame_time - scene_start) >= max_scene
        if changed or too_long:
            boundaries.append((scene_start, frame_time))
            scene_start = frame_time
        previous = histogram
    boundaries.append((scene_start, max(duration, samples[-1][0])))

    merged: list[tuple[float, float]] = []
    for start, end in boundaries:
        if end - start < min_scene and merged:
            merged[-1] = (merged[-1][0], end)
        elif end > start:
            merged.append((start, end))
    return [
        SceneSlice(index=index, start=start, end=end)
        for index, (start, end) in enumerate(merged)
    ]


def representative_frame(path: Path, seconds: float) -> Image.Image:
    """Decode one frame near ``seconds`` for embedding."""
    try:
        with av.open(str(path)) as container:
            stream = container.streams.video[0]
            time_base = float(stream.time_base)
            offset = max(0, int(seconds / time_base))
            container.seek(offset, stream=stream)
            fallback: Image.Image | None = None
            for frame in container.decode(stream):
                if frame.pts is None:
                    continue
                frame_time = float(frame.pts * frame.time_base)
                image = frame.to_image().convert("RGB")  # type: ignore[no-untyped-call]
                if fallback is None:
                    fallback = image
                if frame_time >= seconds - 0.1:
                    return _shrink(image)
            if fallback is not None:
                return _shrink(fallback)
    except (av.error.FFmpegError, OSError) as error:
        raise MediaError("unreadable", f"cannot read frame {path}: {error}") from error
    raise MediaError("unreadable", f"no frame at {seconds:.2f}s in {path}")


def _shrink(image: Image.Image) -> Image.Image:
    image.thumbnail((640, 640))
    return image


def _histogram(image: FloatArray) -> FloatArray:
    per_channel: list[FloatArray] = []
    for channel in range(3):
        counts, _ = np.histogram(image[..., channel], bins=8, range=(0.0, 255.0))
        histogram = counts.astype(np.float32)
        total = float(histogram.sum())
        per_channel.append(histogram / total if total > 0 else histogram)
    return np.stack(per_channel).astype(np.float32)


def _histogram_distance(lhs: FloatArray, rhs: FloatArray) -> float:
    # Total-variation distance per channel, averaged to 0...1.
    return float(np.mean(0.5 * np.abs(lhs - rhs).sum(axis=1)))
