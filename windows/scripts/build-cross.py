#!/usr/bin/env python3
from pathlib import Path
import os,sys,subprocess
r=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(r/"scripts"))
from background_asset import generate as generate_background
generate_background()
zig=os.environ.get('ZIG','zig')
out=r/'dist/windows';out.mkdir(parents=True,exist_ok=True)
subprocess.run([sys.executable,str(r/'scripts/package-windows-icon.py')],check=True)
flags=[zig,'c++','-target','aarch64-windows-gnu','-std=c++17','-O2','-municode','-Wl,--subsystem,windows','-Wno-macro-redefined','-s',str(r/'windows/resources/AppIcon.res')]
subprocess.run(flags+[str(r/'windows/src/main.cpp'),str(r/'windows/src/rendering/D3D12Renderer.cpp'),'-o',str(out/'光影动效-Windows-arm64.exe'),'-ld3d12','-ldxgi','-ld3dcompiler_47','-luser32','-lgdi32','-lcomctl32','-lole32','-luuid'],check=True)
payload=(out/'光影动效-Windows-arm64.exe').read_bytes()
header=r/'windows/src/payload.generated.h'
header.write_text('#pragma once\nstatic const unsigned char kPayload[] = {\n'+','.join(str(i) for i in payload)+'\n};\n')
subprocess.run(flags+[str(r/'windows/src/installer.cpp'),'-o',str(out/'光影动效-Windows-arm64-安装包.exe'),'-luser32','-lshell32','-lole32','-ladvapi32','-luuid'],check=True)
header.unlink()
print('Built Windows ARM64 application and per-user installer.')
