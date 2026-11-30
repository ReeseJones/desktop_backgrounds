#!/usr/bin/env python3
"""Generate RGBA8 star sprite PNG textures for QtQuick.Particles starfield rendering."""

from __future__ import annotations

import math
import os
import struct
import zlib


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    """Standard GLSL-style cubic Hermite smoothstep."""
    if edge0 == edge1:
        return 0.0
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def clamp_byte(val: float) -> int:
    """Clamp normalized float [0, 1] to uint8 [0, 255]."""
    return max(0, min(255, int(round(max(0.0, min(1.0, val)) * 255.0))))


def encode_rgba_png(width: int, height: int, rgba_rows: list[bytes]) -> bytes:
    """Encode raw RGBA8 scanlines as an uncompressed-filter PNG byte buffer."""

    def chunk(tag: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

    raw = b"".join(b"\x00" + row for row in rgba_rows)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(raw, level=9)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", idat)
        + chunk(b"IEND", b"")
    )


def build_star_soft(size: int = 64) -> bytes:
    """Generate a 64x64 pure-white RGBA8 Gaussian core + soft exponential halo sprite."""
    center = (size - 1) * 0.5
    rows: list[bytes] = []
    for y in range(size):
        dy = y - center
        row = bytearray(size * 4)
        for x in range(size):
            dx = x - center
            r = math.hypot(dx, dy)
            core = math.exp(-(r * r) / (2.0 * 2.6 * 2.6))
            halo = 0.26 * math.exp(-r / 8.5)
            edge_fade = 1.0 - smoothstep(22.0, 30.0, r)
            alpha = clamp_byte((core + halo) * edge_fade)
            idx = x * 4
            row[idx] = 255
            row[idx + 1] = 255
            row[idx + 2] = 255
            row[idx + 3] = alpha
        rows.append(bytes(row))
    return encode_rgba_png(size, size, rows)


def build_star_spike(size: int = 128) -> bytes:
    """Generate a 128x128 pure-white RGBA8 bright star sprite with 4-point diffraction spikes."""
    center = (size - 1) * 0.5
    rows: list[bytes] = []
    for y in range(size):
        dy = y - center
        ay = abs(dy)
        row = bytearray(size * 4)
        for x in range(size):
            dx = x - center
            ax = abs(dx)
            r = math.hypot(dx, dy)
            core = math.exp(-(r * r) / (2.0 * 3.2 * 3.2))
            halo = 0.24 * math.exp(-r / 11.0)
            spike_h = math.exp(-ay / 1.35) * math.exp(-ax / 24.0)
            spike_v = math.exp(-ax / 1.35) * math.exp(-ay / 24.0)
            spikes = 0.70 * (spike_h + spike_v)
            edge_fade = 1.0 - smoothstep(48.0, 61.0, r)
            alpha = clamp_byte((core + halo + spikes) * edge_fade)
            idx = x * 4
            row[idx] = 255
            row[idx + 1] = 255
            row[idx + 2] = 255
            row[idx + 3] = alpha
        rows.append(bytes(row))
    return encode_rgba_png(size, size, rows)


def main() -> int:
    script_dir = os.path.dirname(os.path.abspath(__file__))
    images_dir = os.path.normpath(
        os.path.join(script_dir, "..", "package", "contents", "images")
    )
    os.makedirs(images_dir, exist_ok=True)

    soft_path = os.path.join(images_dir, "star_soft.png")
    spike_path = os.path.join(images_dir, "star_spike.png")

    with open(soft_path, "wb") as handle:
        handle.write(build_star_soft(64))
    with open(spike_path, "wb") as handle:
        handle.write(build_star_spike(128))

    print(f"Generated {soft_path} ({os.path.getsize(soft_path)} bytes)")
    print(f"Generated {spike_path} ({os.path.getsize(spike_path)} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
