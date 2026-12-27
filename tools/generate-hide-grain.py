#!/usr/bin/env python3
"""Generate the seamless hide-grain tile used by the AppUI instrument surfaces.

The texture is original project artwork made from deterministic pores and
micro-grain, not a photo or third-party asset. If the finish changes, edit the
constants here and regenerate; do not hand-edit the PNG.
"""

from __future__ import annotations

import math
import random
import struct
import zlib
from pathlib import Path

SIZE = 256
SEED = 77
OUTPUT = Path(__file__).resolve().parents[1] / (
    "packages/AppUI/Sources/AppUI/Resources/Materials/hide-grain.png"
)


def write_png(path: Path, width: int, height: int, rgba: bytes) -> None:
    def chunk(kind: bytes, payload: bytes) -> bytes:
        body = kind + payload
        return struct.pack(">I", len(payload)) + body + struct.pack(
            ">I", zlib.crc32(body) & 0xFFFFFFFF
        )

    rows = []
    for y in range(height):
        start = y * width * 4
        rows.append(b"\x00" + rgba[start : start + width * 4])
    png = bytearray(b"\x89PNG\r\n\x1a\n")
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(b"".join(rows), 9))
    png += chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def main() -> None:
    rng = random.Random(SEED)
    # Premultiplied RGB plus alpha, so light and dark pores composite cleanly.
    alpha = [0.0] * (SIZE * SIZE)
    colors = [[0.0] * (SIZE * SIZE) for _ in range(3)]

    def paint_dot(
        center_x: float,
        center_y: float,
        sigma: float,
        strength: float,
        color: tuple[float, float, float],
    ) -> None:
        reach = max(1, int(math.ceil(sigma * 3.0)))
        for dy in range(-reach, reach + 1):
            for dx in range(-reach, reach + 1):
                distance_sq = dx * dx + dy * dy
                weight = math.exp(-distance_sq / (2.0 * sigma * sigma))
                src_alpha = strength * weight
                if src_alpha <= 0.0005:
                    continue
                x = int(round(center_x) + dx) % SIZE
                y = int(round(center_y) + dy) % SIZE
                index = y * SIZE + x
                dst_alpha = alpha[index]
                out_alpha = src_alpha + dst_alpha * (1.0 - src_alpha)
                for channel in range(3):
                    colors[channel][index] = (
                        color[channel] * src_alpha
                        + colors[channel][index] * (1.0 - src_alpha)
                    )
                alpha[index] = out_alpha

    # Two offset pore grids, jittered per cell so the repeat stays organic.
    cell = 8
    cells = SIZE // cell
    for row in range(cells):
        for column in range(cells):
            base_x = column * cell + rng.uniform(0.8, 7.2)
            base_y = row * cell + rng.uniform(0.8, 7.2)
            paint_dot(
                base_x,
                base_y,
                sigma=rng.uniform(0.72, 1.08),
                strength=rng.uniform(0.035, 0.075),
                color=(1.0, 0.97, 0.90),
            )
            paint_dot(
                base_x + 3.5,
                base_y + 4.0,
                sigma=rng.uniform(0.95, 1.38),
                strength=rng.uniform(0.075, 0.18),
                color=(0.06, 0.045, 0.03),
            )
            if rng.random() < 0.16:
                paint_dot(
                    base_x - 2.6,
                    base_y + 2.1,
                    sigma=rng.uniform(1.4, 2.2),
                    strength=rng.uniform(0.035, 0.075),
                    color=(0.05, 0.035, 0.025),
                )

    # Per-pixel micro-grain, kept well below text contrast thresholds.
    for y in range(SIZE):
        for x in range(SIZE):
            value = rng.random()
            if value < 0.5:
                paint_dot(x, y, sigma=0.42, strength=0.018, color=(0.08, 0.06, 0.04))
            else:
                paint_dot(x, y, sigma=0.42, strength=0.018, color=(1.0, 0.96, 0.88))

    output = bytearray(SIZE * SIZE * 4)
    for index in range(SIZE * SIZE):
        a = alpha[index]
        offset = index * 4
        if a <= 0.0005:
            output[offset : offset + 4] = b"\x00\x00\x00\x00"
            continue
        output[offset + 0] = min(255, int(round(255 * colors[0][index] / a)))
        output[offset + 1] = min(255, int(round(255 * colors[1][index] / a)))
        output[offset + 2] = min(255, int(round(255 * colors[2][index] / a)))
        output[offset + 3] = min(255, int(round(255 * a)))

    write_png(OUTPUT, SIZE, SIZE, bytes(output))
    print(f"wrote {OUTPUT} ({OUTPUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
