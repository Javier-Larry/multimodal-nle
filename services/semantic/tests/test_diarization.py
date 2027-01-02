"""Tests for the lightweight spectral speaker diarization baseline."""

from __future__ import annotations

import wave
from pathlib import Path

import numpy as np
import pytest
from numpy.typing import NDArray

from semantic.analysis import AssetAnalysis
from semantic.diarization import (
    DiarizationError,
    DiarizationResult,
    DiarizerProtocol,
    SpeakerTurn,
    diarize_audio,
    diarize_file,
)
from semantic.index import EmbeddingIndex
from semantic.protocol import (
    AnalyzeAssetRequest,
    DiarizationSegment,
    DiarizeRequest,
    DiarizeResult,
    ProtocolError,
    Response,
    parse_request,
    success,
)
from semantic.service import SemanticService

SAMPLE_RATE = 16_000
TURN_SECONDS = 1.2
TURN_STARTS = [0.2, 1.7, 3.2, 4.7]
TOTAL_SECONDS = 6.2
MIN_SEGMENT_SECONDS = 0.4

FloatArray = NDArray[np.float32]


def _voice(
    f0: float,
    harmonics: list[float],
    seconds: float,
    amplitude: float = 0.1,
) -> FloatArray:
    count = int(seconds * SAMPLE_RATE)
    t = np.arange(count, dtype=np.float64) / SAMPLE_RATE
    signal = np.zeros_like(t)
    for index, weight in enumerate(harmonics, start=1):
        signal += weight * np.sin(2.0 * np.pi * index * f0 * t + index * 0.3)
    peak = float(np.max(np.abs(signal)))
    if peak > 0.0:
        signal = signal / peak * amplitude
    envelope = np.minimum(1.0, np.minimum(t / 0.03, (seconds - t) / 0.03))
    return (signal * envelope).astype(np.float32)


def _dark_voice(seconds: float) -> FloatArray:
    return _voice(110.0, [1.0 / harmonic for harmonic in range(1, 15)], seconds)


def _bright_voice(seconds: float) -> FloatArray:
    return _voice(300.0, [0.2, 0.3, 0.5, 1.0, 1.0, 0.9, 0.7, 0.5, 0.3, 0.2], seconds)


def _mid_voice(seconds: float) -> FloatArray:
    return _voice(190.0, [0.4, 0.8, 1.0, 0.6, 0.2, 0.1, 0.05, 0.05], seconds)


def _mix(
    turns: list[tuple[float, FloatArray]],
    total_seconds: float,
    noise_amplitude: float = 0.0,
    seed: int = 3,
) -> FloatArray:
    total = int(total_seconds * SAMPLE_RATE)
    mixed = np.zeros(total, dtype=np.float64)
    for start, signal in turns:
        first = int(start * SAMPLE_RATE)
        mixed[first : first + signal.size] += signal.astype(np.float64)
    if noise_amplitude > 0.0:
        generator = np.random.default_rng(seed)
        mixed += noise_amplitude * generator.standard_normal(total)
    return mixed.astype(np.float32)


def _two_voice_mix(noise_amplitude: float = 0.0) -> FloatArray:
    turns: list[tuple[float, FloatArray]] = [
        (TURN_STARTS[0], _dark_voice(TURN_SECONDS)),
        (TURN_STARTS[1], _bright_voice(TURN_SECONDS)),
        (TURN_STARTS[2], _dark_voice(TURN_SECONDS)),
        (TURN_STARTS[3], _bright_voice(TURN_SECONDS)),
    ]
    return _mix(turns, TOTAL_SECONDS, noise_amplitude)


def _three_voice_mix() -> FloatArray:
    turns: list[tuple[float, FloatArray]] = [
        (TURN_STARTS[0], _dark_voice(TURN_SECONDS)),
        (TURN_STARTS[1], _bright_voice(TURN_SECONDS)),
        (TURN_STARTS[2], _mid_voice(TURN_SECONDS)),
        (TURN_STARTS[3], _dark_voice(TURN_SECONDS)),
    ]
    return _mix(turns, TOTAL_SECONDS)


def _assert_two_voice_turns(result: DiarizationResult, tolerance: float = 0.05) -> None:
    assert result.speakers == 2
    assert len(result.segments) == len(TURN_STARTS)
    expected_speakers = [0, 1, 0, 1]
    for segment, expected_start, expected_speaker in zip(
        result.segments, TURN_STARTS, expected_speakers, strict=True
    ):
        assert abs(segment.start - expected_start) <= tolerance
        assert abs(segment.end - (expected_start + TURN_SECONDS)) <= tolerance
        assert segment.speaker == expected_speaker


def _assert_valid_turns(result: DiarizationResult) -> None:
    assert 0 <= result.speakers <= 8
    seen: list[int] = []
    previous_end = 0.0
    for segment in result.segments:
        assert segment.start < segment.end
        assert segment.start >= previous_end - 1e-9
        assert segment.end - segment.start >= MIN_SEGMENT_SECONDS - 1e-6
        assert 0 <= segment.speaker < result.speakers
        if segment.speaker not in seen:
            assert segment.speaker == len(seen)
            seen.append(segment.speaker)
        previous_end = segment.end
    assert len(seen) == result.speakers


def _write_wav(path: Path, samples: FloatArray, sample_rate: int = SAMPLE_RATE) -> None:
    pcm = np.clip(samples.astype(np.float64), -1.0, 1.0)
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(sample_rate)
        handle.writeframes((pcm * 32_767.0).astype("<i2").tobytes())


# MARK: - Algorithm


def test_auto_detects_two_alternating_voices() -> None:
    result = diarize_audio(_two_voice_mix(), SAMPLE_RATE)
    _assert_two_voice_turns(result)
    _assert_valid_turns(result)


def test_explicit_num_speakers_recovers_the_same_turns() -> None:
    result = diarize_audio(_two_voice_mix(), SAMPLE_RATE, num_speakers=2)
    _assert_two_voice_turns(result)


def test_noisy_mixture_still_separates_voices() -> None:
    result = diarize_audio(_two_voice_mix(noise_amplitude=0.003), SAMPLE_RATE)
    _assert_two_voice_turns(result, tolerance=0.06)
    _assert_valid_turns(result)


def test_num_speakers_one_and_max_speakers_one_merge_voices() -> None:
    audio = _two_voice_mix()
    for result in (
        diarize_audio(audio, SAMPLE_RATE, num_speakers=1),
        diarize_audio(audio, SAMPLE_RATE, max_speakers=1),
    ):
        assert result.speakers == 1
        assert len(result.segments) >= 1
        assert all(segment.speaker == 0 for segment in result.segments)
        _assert_valid_turns(result)


def test_three_voices_with_explicit_count() -> None:
    result = diarize_audio(_three_voice_mix(), SAMPLE_RATE, num_speakers=3)
    assert result.speakers == 3
    expected_speakers = [0, 1, 2, 0]
    assert len(result.segments) == len(expected_speakers)
    for segment, expected_start, expected_speaker in zip(
        result.segments, TURN_STARTS, expected_speakers, strict=True
    ):
        assert abs(segment.start - expected_start) <= 0.05
        assert segment.speaker == expected_speaker
    _assert_valid_turns(result)


def test_auto_detection_respects_max_speakers() -> None:
    result = diarize_audio(_three_voice_mix(), SAMPLE_RATE, max_speakers=2)
    assert 1 <= result.speakers <= 2
    _assert_valid_turns(result)


def test_continuous_single_voice_yields_one_turn() -> None:
    audio = _mix([(0.0, _dark_voice(3.0))], 3.0)
    result = diarize_audio(audio, SAMPLE_RATE)
    assert result.speakers == 1
    assert len(result.segments) == 1
    segment = result.segments[0]
    assert abs(segment.start - 0.0) <= 0.05
    assert abs(segment.end - 3.0) <= 0.05
    assert segment.speaker == 0


def test_silence_yields_no_speakers() -> None:
    result = diarize_audio(np.zeros(SAMPLE_RATE * 2, dtype=np.float32), SAMPLE_RATE)
    assert result.speakers == 0
    assert result.segments == []


def test_short_audio_yields_single_turn() -> None:
    result = diarize_audio(np.full(100, 0.1, dtype=np.float32), SAMPLE_RATE)
    assert result.speakers == 1
    assert len(result.segments) == 1
    segment = result.segments[0]
    assert segment.start == 0.0
    assert abs(segment.end - 100 / SAMPLE_RATE) < 1e-6
    assert segment.speaker == 0


def test_segments_are_sorted_non_overlapping_and_min_duration() -> None:
    result = diarize_audio(_two_voice_mix(noise_amplitude=0.003), SAMPLE_RATE)
    _assert_valid_turns(result)


def test_diarization_is_deterministic() -> None:
    audio = _two_voice_mix(noise_amplitude=0.003)
    first = diarize_audio(audio, SAMPLE_RATE)
    second = diarize_audio(audio, SAMPLE_RATE)
    assert first == second
    assert first.speakers == 2


# MARK: - Errors


@pytest.mark.parametrize(
    ("num_speakers", "max_speakers"),
    [(0, 4), (9, 4), (3, 2), (None, 0), (None, 9), (1, 0)],
)
def test_invalid_speaker_bounds(num_speakers: int | None, max_speakers: int) -> None:
    with pytest.raises(DiarizationError) as info:
        diarize_audio(
            _two_voice_mix(),
            SAMPLE_RATE,
            num_speakers=num_speakers,
            max_speakers=max_speakers,
        )
    assert info.value.code == "invalid_speakers"


def test_empty_audio_raises() -> None:
    with pytest.raises(DiarizationError) as info:
        diarize_audio(np.zeros(0, dtype=np.float32), SAMPLE_RATE)
    assert info.value.code == "empty_audio"


def test_non_finite_audio_raises() -> None:
    samples = np.array([0.0, float("nan"), 0.1], dtype=np.float32)
    with pytest.raises(DiarizationError) as info:
        diarize_audio(samples, SAMPLE_RATE)
    assert info.value.code == "invalid_audio"


def test_non_mono_audio_raises() -> None:
    with pytest.raises(DiarizationError) as info:
        diarize_audio(np.zeros((2, 100), dtype=np.float32), SAMPLE_RATE)
    assert info.value.code == "invalid_argument"


def test_invalid_tuning_parameters_raise() -> None:
    audio = _two_voice_mix()
    with pytest.raises(DiarizationError) as sample_rate_error:
        diarize_audio(audio, 0)
    assert sample_rate_error.value.code == "invalid_argument"
    with pytest.raises(DiarizationError) as threshold_error:
        diarize_audio(audio, SAMPLE_RATE, merge_threshold=2.5)
    assert threshold_error.value.code == "invalid_argument"
    with pytest.raises(DiarizationError) as duration_error:
        diarize_audio(audio, SAMPLE_RATE, min_segment_duration=-0.1)
    assert duration_error.value.code == "invalid_argument"


# MARK: - Files


def test_file_diarization_end_to_end(tmp_path: Path) -> None:
    path = tmp_path / "two-voices.wav"
    _write_wav(path, _two_voice_mix())
    result = diarize_file(path)
    _assert_two_voice_turns(result, tolerance=0.06)
    _assert_valid_turns(result)


def test_missing_file_raises_not_found(tmp_path: Path) -> None:
    with pytest.raises(DiarizationError) as info:
        diarize_file(tmp_path / "missing.wav")
    assert info.value.code == "not_found"


def test_relative_path_raises_invalid_path() -> None:
    with pytest.raises(DiarizationError) as info:
        diarize_file(Path("relative.wav"))
    assert info.value.code == "invalid_path"


def test_empty_wav_raises(tmp_path: Path) -> None:
    path = tmp_path / "empty.wav"
    _write_wav(path, np.zeros(0, dtype=np.float32))
    with pytest.raises(DiarizationError) as info:
        diarize_file(path)
    assert info.value.code == "empty_audio"


def test_non_audio_file_raises_decode_error(tmp_path: Path) -> None:
    path = tmp_path / "notes.txt"
    path.write_text("this is not audio", encoding="utf-8")
    with pytest.raises(DiarizationError) as info:
        diarize_file(path)
    assert info.value.code in {"no_audio", "unreadable"}


def test_file_level_speaker_bounds_are_validated(tmp_path: Path) -> None:
    path = tmp_path / "two-voices.wav"
    _write_wav(path, _two_voice_mix())
    with pytest.raises(DiarizationError) as info:
        diarize_file(path, num_speakers=5, max_speakers=2)
    assert info.value.code == "invalid_speakers"


# MARK: - Protocol


def test_protocol_parses_diarize_defaults() -> None:
    request = parse_request('{"method": "diarize", "path": "/tmp/talk.mov"}')
    assert isinstance(request, DiarizeRequest)
    assert request.path == "/tmp/talk.mov"
    assert request.asset_id is None
    assert request.max_speakers == 4
    assert request.num_speakers is None


def test_protocol_parses_explicit_diarize_fields() -> None:
    request = parse_request(
        '{"method": "diarize", "path": "/tmp/talk.wav", "asset_id": "asset-1", '
        '"max_speakers": 6, "num_speakers": 3}'
    )
    assert isinstance(request, DiarizeRequest)
    assert request.path == "/tmp/talk.wav"
    assert request.asset_id == "asset-1"
    assert request.max_speakers == 6
    assert request.num_speakers == 3


@pytest.mark.parametrize(
    "payload",
    [
        '{"method": "diarize"}',
        '{"method": "diarize", "path": ""}',
        '{"method": "diarize", "path": "/tmp/a.wav", "max_speakers": 0}',
        '{"method": "diarize", "path": "/tmp/a.wav", "max_speakers": 9}',
        '{"method": "diarize", "path": "/tmp/a.wav", "num_speakers": 0}',
        '{"method": "diarize", "path": "/tmp/a.wav", "num_speakers": 9}',
        '{"method": "diarize", "path": "/tmp/a.wav", "max_speakers": 2, "num_speakers": 3}',
    ],
)
def test_protocol_rejects_invalid_diarize_requests(payload: str) -> None:
    with pytest.raises(ProtocolError):
        parse_request(payload)


def test_diarize_response_roundtrip() -> None:
    response = success(
        DiarizeResult(
            speakers=1,
            segments=[DiarizationSegment(start=0.0, end=1.5, speaker=0)],
        )
    )
    assert response.ok
    assert response.result == {
        "speakers": 1,
        "segments": [{"start": 0.0, "end": 1.5, "speaker": 0}],
    }
    roundtripped = Response.model_validate_json(response.model_dump_json())
    assert roundtripped.ok
    assert roundtripped.result == response.result
    assert DiarizeResult.model_validate(roundtripped.result).speakers == 1


# MARK: - Service


class _StubAnalyzer:
    def analyze(self, request: AnalyzeAssetRequest) -> AssetAnalysis:
        raise NotImplementedError

    def text_embedding(self, text: str) -> FloatArray:
        raise NotImplementedError


class _FixedDiarizer:
    def __init__(
        self,
        result: DiarizationResult | None = None,
        error: DiarizationError | None = None,
    ) -> None:
        self._result = result
        self._error = error

    def diarize(self, request: DiarizeRequest) -> DiarizationResult:
        if self._error is not None:
            raise self._error
        if self._result is None:
            raise AssertionError("fixed diarizer needs a result")
        return self._result


def _service(diarizer: DiarizerProtocol | None = None) -> SemanticService:
    return SemanticService(
        analyzer=_StubAnalyzer(),
        index=EmbeddingIndex(),
        version="test",
        diarizer=diarizer,
    )


def test_service_dispatches_diarize_and_maps_segments() -> None:
    diarizer = _FixedDiarizer(
        result=DiarizationResult(
            speakers=1,
            segments=[
                SpeakerTurn(start=0.0, end=1.25, speaker=0),
                SpeakerTurn(start=1.25, end=2.5, speaker=0),
            ],
        )
    )
    service = _service(diarizer)
    response, should_shutdown = service.handle(
        DiarizeRequest(method="diarize", path="/tmp/talk.wav", asset_id="asset-1")
    )
    assert not should_shutdown
    assert response.ok
    assert response.result == {
        "speakers": 1,
        "segments": [
            {"start": 0.0, "end": 1.25, "speaker": 0},
            {"start": 1.25, "end": 2.5, "speaker": 0},
        ],
    }


def test_service_maps_diarization_errors_to_failures() -> None:
    diarizer = _FixedDiarizer(error=DiarizationError("no_audio", "clip has no audio track"))
    service = _service(diarizer)
    response, should_shutdown = service.handle(
        DiarizeRequest(method="diarize", path="/tmp/silent.mov")
    )
    assert not should_shutdown
    assert not response.ok
    assert response.error is not None
    assert response.error.code == "no_audio"
    assert response.error.message == "clip has no audio track"


def test_service_default_diarizer_runs_on_a_real_file(tmp_path: Path) -> None:
    path = tmp_path / "two-voices.wav"
    _write_wav(path, _two_voice_mix())
    service = _service()
    response, should_shutdown = service.handle(
        DiarizeRequest(method="diarize", path=str(path), num_speakers=2, max_speakers=4)
    )
    assert not should_shutdown
    assert response.ok
    payload = DiarizeResult.model_validate(response.result)
    assert payload.speakers == 2
    assert [segment.speaker for segment in payload.segments] == [0, 1, 0, 1]
    for segment, expected_start in zip(payload.segments, TURN_STARTS, strict=True):
        assert abs(segment.start - expected_start) <= 0.06
