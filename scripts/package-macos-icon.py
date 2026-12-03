#!/usr/bin/env python3
"""Pack the generated PNG sizes into a macOS ICNS file."""
from pathlib import Path
import struct
import sys

if len(sys.argv) != 3:
    raise SystemExit("Usage: package-macos-icon.py <iconset-directory> <output.icns>")

iconset = Path(sys.argv[1])
output = Path(sys.argv[2])
chunks = []
for name, chunk_type in (
    ("icon_16x16.png", b"icp4"),
    ("icon_32x32.png", b"icp5"),
    ("icon_32x32@2x.png", b"icp6"),
    ("icon_128x128.png", b"ic07"),
    ("icon_256x256.png", b"ic08"),
    ("icon_512x512.png", b"ic09"),
    ("icon_512x512@2x.png", b"ic10"),
):
    image = (iconset / name).read_bytes()
    chunks.append(chunk_type + struct.pack(">I", len(image) + 8) + image)

payload = b"".join(chunks)
output.write_bytes(b"icns" + struct.pack(">I", len(payload) + 8) + payload)
