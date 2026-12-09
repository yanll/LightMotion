"""Decode the shared PNG losslessly into one GPU buffer for all native backends."""
from pathlib import Path
import struct
import zlib
import os
import sys

ROOT = Path(__file__).resolve().parents[1]

def background_bytes(source=ROOT / 'design/imgs/bg.png'):
    data = source.read_bytes()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError('Background must be a PNG')
    pos, compressed = 8, bytearray()
    while pos < len(data):
        length = struct.unpack_from('>I', data, pos)[0]
        kind, payload = data[pos+4:pos+8], data[pos+8:pos+8+length]
        if kind == b'IHDR':
            width, height, depth, color, compression, filtering, interlace = struct.unpack('>IIBBBBB', payload)
        if kind == b'IDAT':
            compressed.extend(payload)
        pos += length + 12
    if depth != 8 or color not in (2, 6) or interlace or compression or filtering:
        raise ValueError('Background requires a non-interlaced 8-bit RGB or RGBA PNG')
    channels = 3 if color == 2 else 4
    stride = width * channels
    raw = zlib.decompress(compressed)
    if len(raw) != (stride+1)*height:
        raise ValueError('Invalid background pixel size')
    result = bytearray(struct.pack('<II', width, height))
    previous = bytearray(stride)
    for y in range(height):
        offset = y*(stride+1)
        method = raw[offset]
        row = bytearray(raw[offset+1:offset+1+stride])
        if method > 4:
            raise ValueError('Invalid PNG filter')
        for x in range(stride):
            left = row[x-channels] if x >= channels else 0
            up = previous[x]
            diagonal = previous[x-channels] if x >= channels else 0
            if method == 1: value = left
            elif method == 2: value = up
            elif method == 3: value = (left+up)//2
            elif method == 4:
                p = left+up-diagonal
                distances = (abs(p-left), abs(p-up), abs(p-diagonal))
                value = (left,up,diagonal)[distances.index(min(distances))]
            else: value = 0
            row[x] = (row[x]+value) & 255
        if channels == 4:
            result.extend(row)
        else:
            rgba = bytearray(width*4)
            rgba[0::4], rgba[1::4], rgba[2::4] = row[0::3], row[1::3], row[2::3]
            rgba[3::4] = b'\xff'*width
            result.extend(rgba)
        previous = row
    return bytes(result)

def generate(check=False, apple_only=False):
    sources = [('bg', ROOT / 'design/imgs/bg.png')]
    sources.extend((f'cyber-{i}', ROOT / f'design/imgs/赛博/背景图 ({i}).png') for i in range(1, 6))
    for stem, source in sources:
        pixels = background_bytes(source)
        for name in (f'apple/Resources/Background/{stem}.rgba', f'android/app/src/main/assets/{stem}.rgba', f'windows/resources/{stem}.rgba'):
            if apple_only and not name.startswith("apple/"):
                continue
            path = ROOT / name
            if check:
                if not path.exists() or path.read_bytes() != pixels:
                    raise ValueError(f'Background asset is stale: {name}')
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                if not path.exists() or path.read_bytes() != pixels:
                    temporary = path.with_suffix(f".rgba.{os.getpid()}.tmp")
                    temporary.write_bytes(pixels)
                    temporary.replace(path)

if __name__ == "__main__":
    generate(apple_only="--apple-only" in sys.argv)
