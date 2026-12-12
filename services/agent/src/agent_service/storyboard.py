"""Storyboard frame extraction for vision-capable planners.

The sidecar reads the media itself; frames never cross the socket.
"""

from __future__ import annotations

import io
from pathlib import Path

import av
from PIL import Image

from .protocol import MediaEntry
from .providers import StoryboardImage

IMAGE_SUFFIXES = {".png", ".jpg", ".jpeg", ".heic", ".heif", ".tif", ".tiff", ".webp", ".bmp"}


def extract_storyboard(
    entries: list[MediaEntry],
    max_frames: int,
) -> list[StoryboardImage]:
    if max_frames <= 0 or not entries:
        return []
    per_entry = max(1, max_frames // len(entries))
    images: list[StoryboardImage] = []
    for entry in entries:
        for seconds in _times(entry, per_entry):
            frame = _frame(entry.path, seconds)
            if frame is None:
                continue
            images.append(
                StoryboardImage(
                    label=f"{entry.label or entry.asset_id} @ {seconds:.1f}s",
                    media_type="image/jpeg",
                    data=_jpeg(frame),
                )
            )
            if len(images) >= max_frames:
                return images
    return images


def _times(entry: MediaEntry, limit: int) -> list[float]:
    if entry.scene_times:
        midpoints = [
            entry.scene_times[index]
            for index in range(0, len(entry.scene_times))
        ]
        candidates = midpoints[:limit]
        if candidates:
            return candidates
    return [
        entry.duration_seconds * fraction
        for fraction in (0.2, 0.5, 0.8)
    ][:limit]


def _frame(path: str, seconds: float) -> Image.Image | None:
    if Path(path).suffix.lower() in IMAGE_SUFFIXES:
        try:
            with Image.open(path) as source:
                image = source.convert("RGB")
                image.thumbnail((640, 640))
                return image.copy()
        except OSError:
            return None
    try:
        with av.open(path) as container:
            if not container.streams.video:
                return None
            stream = container.streams.video[0]
            time_base = float(stream.time_base)
            offset = max(0, int(seconds / time_base))
            container.seek(offset, stream=stream)
            fallback: Image.Image | None = None
            for frame in container.decode(stream):
                if frame.pts is None:
                    continue
                image = frame.to_image()  # type: ignore[no-untyped-call]
                if fallback is None:
                    fallback = image.convert("RGB")
                if float(frame.pts * frame.time_base) >= seconds - 0.1:
                    return _shrink(image.convert("RGB"))
            return None if fallback is None else _shrink(fallback)
    except (av.error.FFmpegError, OSError, IndexError):
        return None


def _shrink(image: Image.Image) -> Image.Image:
    image.thumbnail((512, 512))
    return image


def _jpeg(image: Image.Image) -> bytes:
    buffer = io.BytesIO()
    image.save(buffer, format="JPEG", quality=80)
    return buffer.getvalue()
