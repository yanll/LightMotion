#!/usr/bin/env python3
"""Package PNG icon sizes as ICO and Windows resources without a host RC tool."""
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[1]
iconset = ROOT / 'apple/Resources/AppIcon.iconset'
output = ROOT / 'windows/resources'
output.mkdir(parents=True, exist_ok=True)
images = [(size, (iconset / name).read_bytes()) for size, name in (
    (16, 'icon_16x16.png'), (32, 'icon_32x32.png'),
    (64, 'icon_32x32@2x.png'), (128, 'icon_128x128.png'),
    (256, 'icon_256x256.png'),
)]
header = struct.pack('<HHH', 0, 1, len(images))
entries, payload, offset = [], [], 6 + 16 * len(images)
for size, image in images:
    entries.append(struct.pack('<BBBBHHII', size % 256, size % 256, 0, 0, 1, 32, len(image), offset))
    payload.append(image)
    offset += len(image)
(output / 'AppIcon.ico').write_bytes(header + b''.join(entries + payload))

def resource(kind, identifier, data):
    # Ordinal type/name, language-neutral metadata, DWORD-aligned payload.
    header = struct.pack('<IIHHHHIHHII', len(data), 32, 0xffff, kind,
                         0xffff, identifier, 0, 0x1030, 0, 0, 0)
    return header + data + bytes((-len(data)) % 4)

resources = [resource(0, 0, b'')]
group = [header]
for identifier, (size, image) in enumerate(images, 1):
    resources.append(resource(3, identifier, image))  # RT_ICON
    group.append(struct.pack('<BBBBHHIH', size % 256, size % 256, 0, 0, 1, 32, len(image), identifier))
resources.append(resource(10, 102, (ROOT / 'windows/resources/bg.rgba').read_bytes()))
for i in range(1, 6):
    resources.append(resource(10, 102+i, (ROOT / f'windows/resources/cyber-{i}.rgba').read_bytes()))
resources.append(resource(14, 101, b''.join(group)))  # RT_GROUP_ICON
(output / 'AppIcon.res').write_bytes(b''.join(resources))
print('Packaged Windows icon: five sizes, 16–256 px.')
