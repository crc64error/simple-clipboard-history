#!/usr/bin/env python3
"""Flatten the Mac 1024 icon into an opaque iOS App Store icon.

The master SVG has rounded corners, so the Mac PNG has transparent pixels.
App Store icons cannot have an alpha channel. Transparent pixels are
composited onto the icon's own background (#F8F9FA).
"""

import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Simple Clipboard History/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png"
DEST = ROOT / "Simple Clipboard History iOS/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
BACKGROUND = (0xF8, 0xF9, 0xFA)


def chunk(tag: bytes, payload: bytes) -> bytes:
    return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)


def read_rgba(path: Path):
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"{path} is not a PNG")
    offset = 8
    idat = b""
    width = height = None
    while offset < len(data):
        length = struct.unpack(">I", data[offset:offset + 4])[0]
        kind = data[offset + 4:offset + 8]
        payload = data[offset + 8:offset + 8 + length]
        if kind == b"IHDR":
            width, height, bit, color, *_ = struct.unpack(">IIBBBBB", payload)
            if (bit, color) != (8, 6):
                raise SystemExit(f"expected 8-bit RGBA, got bit={bit} color={color}")
        elif kind == b"IDAT":
            idat += payload
        elif kind == b"IEND":
            break
        offset += 12 + length
    if width is None:
        raise SystemExit("PNG missing IHDR")
    raw = zlib.decompress(idat)
    stride = width * 4
    rows = []
    pos = 0
    prev = bytearray(stride)

    def paeth(a, b, c):
        estimate = a + b - c
        da, db, dc = abs(estimate - a), abs(estimate - b), abs(estimate - c)
        if da <= db and da <= dc:
            return a
        if db <= dc:
            return b
        return c

    for _ in range(height):
        filter_type = raw[pos]
        pos += 1
        row = bytearray(raw[pos:pos + stride])
        pos += stride
        if filter_type == 1:
            for x in range(stride):
                left = row[x - 4] if x >= 4 else 0
                row[x] = (row[x] + left) & 255
        elif filter_type == 2:
            for x in range(stride):
                row[x] = (row[x] + prev[x]) & 255
        elif filter_type == 3:
            for x in range(stride):
                left = row[x - 4] if x >= 4 else 0
                row[x] = (row[x] + ((left + prev[x]) // 2)) & 255
        elif filter_type == 4:
            for x in range(stride):
                left = row[x - 4] if x >= 4 else 0
                up = prev[x]
                up_left = prev[x - 4] if x >= 4 else 0
                row[x] = (row[x] + paeth(left, up, up_left)) & 255
        elif filter_type != 0:
            raise SystemExit(f"unsupported PNG filter {filter_type}")
        rows.append(row)
        prev = row
    return width, height, rows


def write_rgb(path: Path, width: int, height: int, rows) -> None:
    raw_rows = []
    for row in rows:
        out = bytearray(width * 3)
        for x in range(width):
            red, green, blue, alpha = row[x * 4:x * 4 + 4]
            cover = alpha / 255
            out[x * 3] = int(round(red * cover + BACKGROUND[0] * (1 - cover)))
            out[x * 3 + 1] = int(round(green * cover + BACKGROUND[1] * (1 - cover)))
            out[x * 3 + 2] = int(round(blue * cover + BACKGROUND[2] * (1 - cover)))
        raw_rows.append(b"\x00" + bytes(out))
    compressed = zlib.compress(b"".join(raw_rows), 9)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", compressed) + chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def main() -> None:
    source = Path(sys.argv[1]) if len(sys.argv) > 1 else SOURCE
    width, height, rows = read_rgba(source)
    write_rgb(DEST, width, height, rows)
    print(f"Wrote opaque {width}x{height} iOS icon to {DEST}")


if __name__ == "__main__":
    main()
