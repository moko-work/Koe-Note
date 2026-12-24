# アプリアイコンを生成する
import struct
import zlib
from pathlib import Path

S = 1024
BG = (255, 255, 255)
BARS = [
    (220, (174, 174, 178)),
    (420, (28, 28, 30)),
    (640, (255, 149, 0)),
    (420, (28, 28, 30)),
    (220, (174, 174, 178)),
]
BW = 92
GAP = 56


def pixel(x, y):
    total = len(BARS) * BW + (len(BARS) - 1) * GAP
    left = (S - total) // 2
    for i, (h, color) in enumerate(BARS):
        cx = left + i * (BW + GAP) + BW // 2
        top = (S - h) // 2 + BW // 2
        bottom = (S + h) // 2 - BW // 2
        cy = min(max(y, top), bottom)
        if (x - cx) ** 2 + (y - cy) ** 2 <= (BW // 2) ** 2:
            return color
    return BG


def write_png(path, size):
    rows = []
    for y in range(size):
        row = bytearray()
        for x in range(size):
            row += bytes(pixel(x * S // size, y * S // size))
        rows.append(b"\x00" + bytes(row))
    raw = zlib.compress(b"".join(rows))

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", raw)
    png += chunk(b"IEND", b"")
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_bytes(png)


write_png("icon/AppIcon1024x1024.png", 1024)
write_png("KoeNote/Assets.xcassets/AppIcon.appiconset/AppIcon1024x1024.png", 1024)
for name, size in [
    ("AppIcon60x60@2x.png", 120),
    ("AppIcon60x60@3x.png", 180),
    ("AppIcon76x76@2x.png", 152),
    ("AppIcon83.5x83.5@2x.png", 167),
]:
    write_png(f"icon/{name}", size)
