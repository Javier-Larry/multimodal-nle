"""Lightweight, deterministic speaker diarization built on NumPy spectral features.

This is a local baseline, not a neural diarizer: it analyzes mono 16 kHz audio
with frame-level log-mel energies, pools speech frames into short chunks,
clusters the chunks with average-linkage agglomerative clustering, and
re-labels frames with a Viterbi pass. It is deterministic and dependency-light
so it can run beside the embedding models without downloading another model.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Protocol

import numpy as np
from numpy.typing import NDArray

from .media import FloatArray, MediaError, decode_audio
from .protocol import DiarizeRequest

ANALYSIS_SAMPLE_RATE = 16_000
FRAME_LENGTH = 400
HOP_LENGTH = 160
FFT_SIZE = 512
MEL_BANDS = 24
MEL_MIN_HZ = 60.0
MEL_MAX_HZ = 7_600.0
BLOCK_FRAMES = 256
CHUNK_FRAMES = 40
MIN_CHUNK_FRAMES = 10
VAD_RELATIVE_DB = 20.0
VAD_FLOOR_DB = -70.0
VAD_MIN_DYNAMIC_RANGE_DB = 15.0
VAD_NOISE_MARGIN_DB = 8.0
VAD_BRIDGE_FRAMES = 3
DEFAULT_MAX_SPEAKERS = 4
DEFAULT_MIN_SEGMENT_SECONDS = 0.4
DEFAULT_MERGE_GAP_SECONDS = 0.2
DEFAULT_MERGE_THRESHOLD = 0.30
SWITCH_PENALTY = 0.5

Float64Array = NDArray[np.float64]
Int64Array = NDArray[np.int64]
BoolArray = NDArray[np.bool_]
RawSegment = tuple[int, float, float]


class DiarizationError(Exception):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass(frozen=True)
class SpeakerTurn:
    start: float
    end: float
    speaker: int


@dataclass(frozen=True)
class DiarizationResult:
    speakers: int
    segments: list[SpeakerTurn]


class DiarizerProtocol(Protocol):
    def diarize(self, request: DiarizeRequest) -> DiarizationResult: ...


class Diarizer:
    """Default file-backed diarizer used by the semantic service."""

    def diarize(self, request: DiarizeRequest) -> DiarizationResult:
        return diarize_file(
            Path(request.path),
            num_speakers=request.num_speakers,
            max_speakers=request.max_speakers,
        )


def _validate_speaker_bounds(num_speakers: int | None, max_speakers: int) -> None:
    if not 1 <= max_speakers <= 8:
        raise DiarizationError("invalid_speakers", "max_speakers must be between 1 and 8")
    if num_speakers is None:
        return
    if not 1 <= num_speakers <= 8:
        raise DiarizationError("invalid_speakers", "num_speakers must be between 1 and 8")
    if num_speakers > max_speakers:
        raise DiarizationError(
            "invalid_speakers", "num_speakers must not exceed max_speakers"
        )


def _hz_to_mel(hz: float) -> float:
    return 2595.0 * float(np.log10(1.0 + hz / 700.0))


def _mel_to_hz(mel: float) -> float:
    return 700.0 * (float(10.0 ** (mel / 2595.0)) - 1.0)


def _mel_filterbank() -> Float64Array:
    """Triangular mel filters over the positive frequencies of an rfft bank."""
    bins = FFT_SIZE // 2 + 1
    frequencies = np.linspace(0.0, ANALYSIS_SAMPLE_RATE / 2.0, bins)
    mel_points = np.linspace(_hz_to_mel(MEL_MIN_HZ), _hz_to_mel(MEL_MAX_HZ), MEL_BANDS + 2)
    hz_points = np.array([_mel_to_hz(float(point)) for point in mel_points], dtype=np.float64)
    bank = np.zeros((MEL_BANDS, bins), dtype=np.float64)
    for band in range(MEL_BANDS):
        lower = hz_points[band]
        center = hz_points[band + 1]
        upper = hz_points[band + 2]
        rising = (frequencies - lower) / max(center - lower, 1e-9)
        falling = (upper - frequencies) / max(upper - center, 1e-9)
        bank[band] = np.maximum(0.0, np.minimum(rising, falling))
    return bank


def _hann_window() -> Float64Array:
    indexes = np.arange(FRAME_LENGTH, dtype=np.float64)
    return 0.5 - 0.5 * np.cos(2.0 * np.pi * indexes / FRAME_LENGTH)


def _unit_rows(matrix: Float64Array) -> Float64Array:
    norms = np.linalg.norm(matrix, axis=1, keepdims=True)
    return matrix / np.maximum(norms, 1e-9)


def _frame_analysis(
    samples: Float64Array, window: Float64Array, bank: Float64Array
) -> tuple[Float64Array, Float64Array]:
    """Return per-frame mean-square energy and unit-normalized log-mel features."""
    windows = np.lib.stride_tricks.sliding_window_view(samples, FRAME_LENGTH)
    frame_count = 1 + (windows.shape[0] - 1) // HOP_LENGTH
    energy = np.empty(frame_count, dtype=np.float64)
    features = np.empty((frame_count, MEL_BANDS), dtype=np.float64)
    for first in range(0, frame_count, BLOCK_FRAMES):
        last = min(first + BLOCK_FRAMES, frame_count)
        block = np.array(
            windows[first * HOP_LENGTH : last * HOP_LENGTH : HOP_LENGTH],
            dtype=np.float64,
        )
        energy[first:last] = np.mean(block * block, axis=1)
        spectrum = np.fft.rfft(block * window, n=FFT_SIZE, axis=1)
        power = spectrum.real * spectrum.real + spectrum.imag * spectrum.imag
        mel = power @ bank.T
        # A small floor keeps log-mel finite for digitally silent frames.
        log_mel = np.log(mel + 1e-10)
        centered = log_mel - log_mel.mean(axis=1, keepdims=True)
        norms = np.linalg.norm(centered, axis=1, keepdims=True)
        features[first:last] = centered / np.maximum(norms, 1e-9)
    return energy, features


def _active_frames(energy: Float64Array) -> BoolArray:
    frame_db = 10.0 * np.log10(np.maximum(energy, 1e-12))
    peak_db = float(np.percentile(frame_db, 95.0))
    threshold = max(peak_db - VAD_RELATIVE_DB, VAD_FLOOR_DB)
    # Only trust the quietest frames as a noise floor when the signal has real
    # dynamic range; otherwise a constant tone's frames would masquerade as noise.
    noise_floor_db = float(np.percentile(frame_db, 10.0))
    if noise_floor_db < peak_db - VAD_MIN_DYNAMIC_RANGE_DB:
        threshold = max(threshold, noise_floor_db + VAD_NOISE_MARGIN_DB)
    active = (frame_db > threshold) & (energy > 1e-10)
    if not bool(np.any(active)):
        return active
    bridged = active.copy()
    indexes = np.flatnonzero(active)
    for left, right in zip(indexes[:-1], indexes[1:], strict=True):
        gap = int(right - left - 1)
        if 0 < gap <= VAD_BRIDGE_FRAMES:
            bridged[int(left) + 1 : int(right)] = True
    return bridged


def _runs(mask: BoolArray) -> list[tuple[int, int]]:
    padded = np.concatenate([np.zeros(1, dtype=np.int8), mask.astype(np.int8), np.zeros(1, dtype=np.int8)])
    edges = np.diff(padded)
    starts = np.flatnonzero(edges == 1)
    ends = np.flatnonzero(edges == -1)
    return [(int(start), int(end)) for start, end in zip(starts, ends, strict=True)]


def _chunk_runs(runs: list[tuple[int, int]]) -> list[tuple[int, int, int]]:
    chunks: list[tuple[int, int, int]] = []
    for run_index, (start, end) in enumerate(runs):
        boundaries = list(range(start, end, CHUNK_FRAMES))
        if len(boundaries) > 1 and end - boundaries[-1] < MIN_CHUNK_FRAMES:
            boundaries.pop()
        for index, chunk_start in enumerate(boundaries):
            chunk_end = boundaries[index + 1] if index + 1 < len(boundaries) else end
            chunks.append((run_index, chunk_start, chunk_end))
    return chunks


def _agglomerate(
    features: Float64Array,
    num_speakers: int | None,
    max_speakers: int,
    merge_threshold: float,
) -> tuple[Int64Array, Float64Array]:
    """Average-linkage cosine clustering of unit-vector chunks.

    For unit vectors the cosine distance between normalized cluster means equals
    the average pairwise cosine distance, so merging by centroid distance is
    exactly average linkage while staying O(n^2) per merge.
    """
    count = int(features.shape[0])
    if count == 1:
        return np.zeros(1, dtype=np.int64), _unit_rows(features.astype(np.float64))
    sums = features.astype(np.float64).copy()
    members: list[list[int]] = [[index] for index in range(count)]
    target = min(num_speakers, count, max_speakers) if num_speakers is not None else None
    while len(members) > 1:
        units = _unit_rows(sums)
        distances = 1.0 - units @ units.T
        np.fill_diagonal(distances, np.inf)
        flat = int(np.argmin(distances))
        row, column = divmod(flat, len(members))
        if row > column:
            row, column = column, row
        best = float(distances[row, column])
        if target is not None:
            if len(members) <= target:
                break
        elif len(members) <= max_speakers and best > merge_threshold:
            break
        members[row].extend(members[column])
        sums[row] += sums[column]
        members.pop(column)
        sums = np.delete(sums, column, axis=0)
    labels = np.empty(count, dtype=np.int64)
    for label, member in enumerate(members):
        for chunk in member:
            labels[chunk] = label
    return labels, _unit_rows(sums)


def _viterbi(similarities: Float64Array, switch_penalty: float) -> list[int]:
    count, speaker_count = similarities.shape
    if speaker_count == 1:
        return [0] * count
    scores = similarities[0].copy()
    back = np.zeros((count, speaker_count), dtype=np.int64)
    for step in range(1, count):
        order = np.argsort(-scores, kind="stable")
        best_index = int(order[0])
        best_value = float(scores[best_index])
        second_value = float(scores[int(order[1])])
        next_scores = np.empty(speaker_count, dtype=np.float64)
        for speaker in range(speaker_count):
            stay_value = float(scores[speaker])
            if speaker == best_index:
                other_index = int(order[1])
                other_value = second_value
            else:
                other_index = best_index
                other_value = best_value
            if other_value - switch_penalty > stay_value:
                next_scores[speaker] = other_value - switch_penalty + float(similarities[step, speaker])
                back[step, speaker] = other_index
            else:
                next_scores[speaker] = stay_value + float(similarities[step, speaker])
                back[step, speaker] = speaker
        scores = next_scores
    labels = [0] * count
    current = int(np.argmax(scores))
    labels[count - 1] = current
    for step in range(count - 1, 0, -1):
        current = int(back[step, current])
        labels[step - 1] = current
    return labels


def _merge_same_speaker(segments: list[RawSegment], merge_gap: float) -> list[RawSegment]:
    merged: list[RawSegment] = []
    for speaker, start, end in segments:
        if merged and merged[-1][0] == speaker and start - merged[-1][2] <= merge_gap:
            previous_speaker, previous_start, previous_end = merged[-1]
            merged[-1] = (previous_speaker, previous_start, max(previous_end, end))
        else:
            merged.append((speaker, start, end))
    return merged


def _absorb_short_segments(
    segments: list[RawSegment], min_duration: float, merge_gap: float
) -> list[RawSegment]:
    current = _merge_same_speaker(segments, merge_gap)
    while len(current) > 1:
        short_index: int | None = None
        for index, (_, start, end) in enumerate(current):
            if end - start < min_duration:
                short_index = index
                break
        if short_index is None:
            break
        _, start, end = current[short_index]
        previous = current[short_index - 1] if short_index > 0 else None
        following = current[short_index + 1] if short_index + 1 < len(current) else None
        if previous is not None and following is not None:
            # Ties go to the previous segment so the outcome stays deterministic.
            choose_previous = (previous[2] - previous[1]) >= (following[2] - following[1])
        else:
            choose_previous = previous is not None
        if choose_previous and previous is not None:
            current[short_index - 1] = (previous[0], previous[1], max(previous[2], end))
            current.pop(short_index)
        elif following is not None:
            current[short_index + 1] = (following[0], min(following[1], start), following[2])
            current.pop(short_index)
        current = _merge_same_speaker(current, merge_gap)
    return current


def _renumber(segments: list[RawSegment]) -> DiarizationResult:
    mapping: dict[int, int] = {}
    turns: list[SpeakerTurn] = []
    for speaker, start, end in segments:
        if speaker not in mapping:
            mapping[speaker] = len(mapping)
        turns.append(
            SpeakerTurn(
                start=round(start, 6),
                end=round(end, 6),
                speaker=mapping[speaker],
            )
        )
    return DiarizationResult(speakers=len(mapping), segments=turns)


def diarize_audio(
    audio: FloatArray,
    sample_rate: int = ANALYSIS_SAMPLE_RATE,
    *,
    num_speakers: int | None = None,
    max_speakers: int = DEFAULT_MAX_SPEAKERS,
    merge_threshold: float = DEFAULT_MERGE_THRESHOLD,
    min_segment_duration: float = DEFAULT_MIN_SEGMENT_SECONDS,
) -> DiarizationResult:
    """Cluster speech in mono audio into speaker turns.

    Parameters are tuned for 16 kHz mono audio as produced by ``decode_audio``.
    """
    _validate_speaker_bounds(num_speakers, max_speakers)
    if sample_rate <= 0:
        raise DiarizationError("invalid_argument", "sample_rate must be positive")
    if not np.isfinite(merge_threshold) or not 0.0 <= merge_threshold <= 2.0:
        raise DiarizationError(
            "invalid_argument", "merge_threshold must be finite and between 0 and 2"
        )
    if not np.isfinite(min_segment_duration) or min_segment_duration < 0.0:
        raise DiarizationError(
            "invalid_argument", "min_segment_duration must be finite and non-negative"
        )
    if audio.ndim != 1:
        raise DiarizationError("invalid_argument", "audio must be mono (one-dimensional)")
    if audio.size == 0:
        raise DiarizationError("empty_audio", "audio is empty")
    samples = np.asarray(audio, dtype=np.float64)
    if not bool(np.all(np.isfinite(samples))):
        raise DiarizationError("invalid_audio", "audio contains non-finite samples")
    if samples.size < FRAME_LENGTH:
        samples = np.concatenate([samples, np.zeros(FRAME_LENGTH - samples.size, dtype=np.float64)])
    duration = float(audio.size) / float(sample_rate)
    energy, features = _frame_analysis(samples, _hann_window(), _mel_filterbank())
    active = _active_frames(energy)
    runs = _runs(active)
    if not runs:
        return DiarizationResult(speakers=0, segments=[])
    chunks = _chunk_runs(runs)
    chunk_features = np.empty((len(chunks), MEL_BANDS), dtype=np.float64)
    for index, (_, start, end) in enumerate(chunks):
        chunk_features[index] = features[start:end].mean(axis=0)
    chunk_features = _unit_rows(chunk_features)
    _, centroids = _agglomerate(chunk_features, num_speakers, max_speakers, merge_threshold)
    # Chunk clustering gives speaker centroids; frames are then re-labeled at
    # 10 ms resolution and smoothed with Viterbi so turn boundaries stay sharp.
    run_labels: list[list[int]] = []
    for start, end in runs:
        similarities = features[start:end] @ centroids.T
        run_labels.append(_viterbi(similarities, SWITCH_PENALTY))
    raw: list[RawSegment] = []
    for (run_start, _), labels in zip(runs, run_labels, strict=True):
        index = 0
        while index < len(labels):
            end_index = index + 1
            while end_index < len(labels) and labels[end_index] == labels[index]:
                end_index += 1
            start_time = (run_start + index) * HOP_LENGTH / sample_rate
            end_time = min(
                duration,
                (run_start + end_index - 1) * HOP_LENGTH / sample_rate + FRAME_LENGTH / sample_rate,
            )
            raw.append((labels[index], start_time, end_time))
            index = end_index
    cleaned = _absorb_short_segments(raw, min_segment_duration, DEFAULT_MERGE_GAP_SECONDS)
    return _renumber(cleaned)


def diarize_file(
    path: Path,
    *,
    num_speakers: int | None = None,
    max_speakers: int = DEFAULT_MAX_SPEAKERS,
) -> DiarizationResult:
    _validate_speaker_bounds(num_speakers, max_speakers)
    if not path.is_absolute():
        raise DiarizationError("invalid_path", "asset path must be absolute")
    if not path.is_file():
        raise DiarizationError("not_found", f"asset not found: {path}")
    try:
        audio = decode_audio(path, ANALYSIS_SAMPLE_RATE)
    except MediaError as error:
        raise DiarizationError(error.code, error.message) from error
    if audio.size == 0:
        raise DiarizationError("empty_audio", f"{path} decoded to an empty audio stream")
    return diarize_audio(
        audio,
        ANALYSIS_SAMPLE_RATE,
        num_speakers=num_speakers,
        max_speakers=max_speakers,
    )
