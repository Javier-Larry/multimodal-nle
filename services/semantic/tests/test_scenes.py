import numpy as np

from semantic.media import _histogram, _histogram_distance


def _image(value: int) -> np.ndarray:
    return np.full((18, 32, 3), float(value), dtype=np.float32)


def test_identical_images_have_zero_distance() -> None:
    histogram = _histogram(_image(120))
    assert _histogram_distance(histogram, histogram) == 0.0


def test_black_and_white_are_far_apart() -> None:
    distance = _histogram_distance(_histogram(_image(0)), _histogram(_image(255)))
    assert distance > 0.9
    assert distance <= 1.0


def test_histogram_is_normalized_per_channel() -> None:
    histogram = _histogram(_image(64))
    assert histogram.shape == (3, 8)
    assert np.allclose(histogram.sum(axis=1), 1.0)
