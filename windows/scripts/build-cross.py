#!/usr/bin/env python3
from pathlib import Path
import os
import subprocess
import sys

r = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(r / 'scripts'))
from background_asset import generate as generate_background

generate_background()
zig = os.environ.get('ZIG', 'zig')
out = r / 'dist/windows'
out.mkdir(parents=True, exist_ok=True)
subprocess.run([sys.executable, str(r / 'scripts/package-windows-icon.py')], check=True)

for arch, target in (('arm64', 'aarch64-windows-gnu'), ('x86', 'x86-windows-gnu')):
    flags = [zig, 'c++', '-target', target, '-std=c++17', '-O2', '-municode',
             '-Wl,--subsystem,windows', '-Wno-macro-redefined', '-s',
             str(r / 'windows/resources/AppIcon.res')]
    app = out / f'光影动效-Windows-{arch}.exe'
    installer = out / f'光影动效-Windows-{arch}-安装包.exe'
    subprocess.run(flags + [str(r / 'windows/src/main.cpp'),
                            str(r / 'windows/src/audio/LoopbackCapture.cpp'),
                            str(r / 'windows/src/rendering/D3D12Renderer.cpp'),
                            '-o', str(app), '-ld3d12', '-ldxgi', '-ld3dcompiler_47',
                            '-luser32', '-lgdi32', '-lcomctl32', '-lole32', '-luuid', '-lksuser'], check=True)
    payload = app.read_bytes()
    header = r / 'windows/src/payload.generated.h'
    header.write_text('#pragma once\nstatic const unsigned char kPayload[] = {\n' +
                      ','.join(str(byte) for byte in payload) + '\n};\n')
    try:
        subprocess.run(flags + [str(r / 'windows/src/installer.cpp'), '-o', str(installer),
                                '-luser32', '-lshell32', '-lole32', '-ladvapi32', '-luuid'], check=True)
    finally:
        header.unlink()
    print(f'Built Windows {arch} application and per-user installer.')
