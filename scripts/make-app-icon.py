#!/usr/bin/env python3
"""Write packaging/AppIcon.icns: an opaque Phosphor mark at every macOS size.

The artwork fills the square. macOS applies the rounded-rect mask, so a
transparent margin would show up as a grey plate behind a small glyph.
The phi's stem extends past the ring so it does not read as a plus.
"""

import struct
import zlib
from pathlib import Path

# Deep ink and a warm glyph. Opaque in every pixel.
BG = (18, 52, 58)
FG = (246, 240, 226)

# icns PNG types. Pixel size, then the OSType codes that use that bitmap.
SIZES = [
    (16, [b"icp4"]),
    (32, [b"icp5", b"ic11"]),
    (64, [b"icp6", b"ic12"]),
    (128, [b"ic07"]),
    (256, [b"ic08", b"ic13"]),
    (512, [b"ic09", b"ic14"]),
    (1024, [b"ic10"]),
]


def inside(x, y):
    """x, y are 0..1 across the icon. True when the sample is on the phi."""
    dx = x - 0.5
    dy = y - 0.5
    radius = (dx * dx + dy * dy) ** 0.5
    ring = abs(radius - 0.20) <= 0.038
    stem = abs(dx) <= 0.034 and abs(dy) <= 0.355
    return ring or stem


def render(size):
    scale = 4 if size <= 256 else 2
    samples = scale * scale
    raw = bytearray()
    for y in range(size):
        raw.append(0)  # filter
        for x in range(size):
            hits = 0
            for sy in range(scale):
                for sx in range(scale):
                    px = (x * scale + sx + 0.5) / (size * scale)
                    py = (y * scale + sy + 0.5) / (size * scale)
                    if inside(px, py):
                        hits += 1
            cover = hits / samples
            r = int(BG[0] + (FG[0] - BG[0]) * cover)
            g = int(BG[1] + (FG[1] - BG[1]) * cover)
            b = int(BG[2] + (FG[2] - BG[2]) * cover)
            raw.extend((r, g, b, 255))
    return raw


def png(size, raw):
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def icns(images):
    body = b"".join(images)
    return b"icns" + struct.pack(">I", 8 + len(body)) + body


def main():
    root = Path(__file__).resolve().parents[1]
    parts = []
    for size, codes in SIZES:
        blob = png(size, render(size))
        for code in codes:
            parts.append(code + struct.pack(">I", 8 + len(blob)) + blob)
    out = root / "packaging" / "AppIcon.icns"
    out.write_bytes(icns(parts))
    print(f"wrote {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
