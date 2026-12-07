#!/usr/bin/env python3
import os, subprocess, pathlib, sys
r=pathlib.Path(__file__).resolve().parents[1]
if (r.parent/'scripts/background_asset.py').exists():
 sys.path.insert(0,str(r.parent/'scripts'))
 from background_asset import generate as generate_background
 generate_background()
else:
 # build.sh generates the shared asset before copying Android to its ASCII staging path.
 import struct
 background=r/'app/src/main/assets/bg.rgba'
 with background.open('rb') as asset:
  width,height=struct.unpack('<II',asset.read(8))
 if not width or not height or background.stat().st_size!=8+width*height*4:
  sys.exit('Invalid staged background asset; rebuild with android/scripts/build.sh.')
p={}
if (r/'local.properties').exists():
 for line in (r/'local.properties').read_text().splitlines():
  if '=' in line: k,v=line.split('=',1); p[k.strip()]=v.strip()
sdk=pathlib.Path(os.environ.get('ANDROID_HOME',p.get('sdk.dir',str(pathlib.Path.home()/'Library/Android/sdk'))))
ndk=os.environ.get('ANDROID_NDK_HOME',p.get('ndk.dir',''))
if not ndk:
 candidates=sorted((sdk/'ndk').glob('*')) if (sdk/'ndk').exists() else []
 if candidates: ndk=str(candidates[-1])
if not ndk: sys.exit('NDK not found. Set ANDROID_NDK_HOME or ndk.dir in local.properties. Existing SDK is reused; no automatic SDK downloads.')
ndk=pathlib.Path(ndk)
host='darwin-x86_64' if sys.platform=='darwin' else 'linux-x86_64'
compiler=ndk/'toolchains/llvm/prebuilt'/host/'bin/clang++'
glslc=ndk/'shader-tools'/host/'glslc'
assets=r/'app/src/main/assets/shaders'; assets.mkdir(parents=True,exist_ok=True)
for source in sorted((r/'app/src/main/shaders').glob('*')):
 if source.suffix in {'.vert','.frag'}:
  subprocess.run([str(glslc),'-O',str(source),'-o',str(assets/(source.name+'.spv'))],check=True)
for abi,target in [('arm64-v8a','aarch64-linux-android26')]:
 out=r/'app/src/main/jniLibs'/abi; out.mkdir(parents=True,exist_ok=True)
 subprocess.run([str(compiler),f'--target={target}','-O3','-std=c++17','-fPIC','-shared','-static-libstdc++','-DVK_USE_PLATFORM_ANDROID_KHR',str(r/'app/src/main/cpp/renderer.cpp'),'-o',str(out/'libluma.so'),'-lvulkan','-landroid','-llog','-Wl,-z,max-page-size=16384','-Wl,--build-id=sha1'],check=True)
print('Built Vulkan shaders + arm64-v8a libraries (16 KB page alignment).')
