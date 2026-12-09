#!/usr/bin/env python3
"""Validate native artifacts and export installers, source and checksums."""
import argparse
from datetime import date
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import struct
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
VERSION = plistlib.loads((ROOT/'apple/macOS/Info.plist').read_bytes())['CFBundleShortVersionString']


def run(*args):
    return subprocess.check_output([str(v) for v in args], stderr=subprocess.STDOUT, text=True).strip()


def require(value, message):
    if not value:
        raise RuntimeError(message)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate_windows(path, architecture):
    data = path.read_bytes()
    pe = struct.unpack_from('<I', data, 0x3c)[0]
    require(data[pe:pe+4] == b'PE\0\0', f'Invalid PE: {path}')
    machine, magic, import_offset = {
        'ARM64': (0xaa64, 0x20b, 120),
        'x86': (0x14c, 0x10b, 104),
    }[architecture]
    require(struct.unpack_from('<H', data, pe+4)[0] == machine, f'Not {architecture}: {path}')
    sections = struct.unpack_from('<H', data, pe+6)[0]
    optional_size = struct.unpack_from('<H', data, pe+20)[0]
    optional = pe+24
    require(struct.unpack_from('<H', data, optional)[0] == magic, f'Incorrect PE format: {path}')
    import_rva = struct.unpack_from('<I', data, optional+import_offset)[0]
    table = optional+optional_size

    def offset(rva):
        for n in range(sections):
            virtual_size, address, size, raw = struct.unpack_from('<IIII', data, table+n*40+8)
            if address <= rva < address+max(virtual_size, size):
                return raw+rva-address
        raise RuntimeError(f'Invalid PE address: {rva}')

    imports = []
    if import_rva:
        pos = offset(import_rva)
        while any(data[pos:pos+20]):
            name = offset(struct.unpack_from('<I', data, pos+12)[0])
            imports.append(data[name:data.index(b'\0', name)].decode())
            pos += 20
    require(not any(token in name.lower() for name in imports for token in ('libc++', 'libstdc++', 'libgcc')), f'External C++ runtime: {imports}')
    return imports


def validate_apk(path, effects, sdk, ndk):
    with zipfile.ZipFile(path) as archive:
        require(archive.testzip() is None, f'Corrupt APK: {path}')
        libs = [n for n in archive.namelist() if n.startswith('lib/') and n.endswith('.so')]
        require(libs == ['lib/arm64-v8a/libluma.so'], f'Unexpected ABI libraries: {libs}')
        elf = archive.read(libs[0])
        require(elf[:4] == b'\x7fELF' and struct.unpack_from('<H', elf, 18)[0] == 183, 'Not ARM64 ELF')
        expected = {'assets/shaders/fullscreen.vert.spv'} | {f'assets/shaders/{e["id"]}.frag.spv' for e in effects}
        actual = {n for n in archive.namelist() if n.startswith('assets/shaders/') and not n.endswith('/')}
        require(actual == expected, f'Incorrect shader assets in {path}: {actual}')
        for name in expected:
            require(archive.read(name)[:4] == b'\x03\x02\x23\x07', f'Invalid SPIR-V: {name}')
        shader_tools = ndk/'shader-tools/darwin-x86_64'
        with tempfile.TemporaryDirectory(prefix='luma-spirv-check-') as temporary:
            for source in sorted((ROOT/'android/app/src/main/shaders').glob('*')):
                if source.suffix not in {'.vert', '.frag'}:
                    continue
                compiled = Path(temporary)/(source.name+'.spv')
                run(shader_tools/'glslc', '-O', source, '-o', compiled)
                run(shader_tools/'spirv-val', compiled)
                require(compiled.read_bytes() == archive.read('assets/shaders/'+compiled.name), f'APK shader does not match optimized current source: {source.name}')
    build_tools = sdk/'build-tools/36.0.0'
    signature = run(build_tools/'apksigner', 'verify', '--verbose', path)
    require('Verified using v2 scheme (APK Signature Scheme v2): true' in signature, f'Missing APK v2 signature: {path}')
    run(build_tools/'zipalign', '-c', '-P', '16', '4', path)
    metadata = run(build_tools/'aapt', 'dump', 'badging', path)
    expected_version = re.search(r'versionName\s*=\s*"([^"]+)"', (ROOT/'android/app/build.gradle.kts').read_text()).group(1)
    require(f"versionName='{expected_version}'" in metadata, 'Outdated APK version')
    return f'ARM64 ELF, {len(effects)} optimized effect SPIR-V assets matching source, SPIR-V validation, APK v2 signature, 16 KB ZIP alignment'


def source_archive(target):
    excluded = {'build', 'dist', '.gradle', '.git', 'jniLibs', 'xcuserdata', '__pycache__', '.idea', '.codex', '.agents'}
    with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED) as archive:
        for folder, dirs, files in os.walk(ROOT):
            dirs[:] = sorted(d for d in dirs if d not in excluded)
            for name in sorted(files):
                path = Path(folder)/name
                if name in {'local.properties', '.DS_Store'} or path.suffix in {'.spv', '.idsig', '.pyc', '.keystore', '.jks', '.p12', '.mobileprovision'}:
                    continue
                archive.write(path, 'LightMotion/'+path.relative_to(ROOT).as_posix())
    with zipfile.ZipFile(target) as archive:
        require(archive.testzip() is None, 'Corrupt source archive')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output-dir', required=True, type=Path)
    parser.add_argument('--platform', choices=['all', 'macos'], default='all')
    args = parser.parse_args()
    out = args.output_dir.resolve()
    require(out != ROOT and ROOT not in out.parents, 'Export outside the source tree to avoid recursive archives')
    out.mkdir(parents=True, exist_ok=True)
    run('python3', ROOT/'scripts/generate-shaders.py', '--check')
    effects = json.loads((ROOT/'design/effects/catalog.json').read_text())
    app = ROOT/'dist/macos/光影动效.app'
    info = plistlib.loads((app/'Contents/Info.plist').read_bytes())
    require(info['CFBundleShortVersionString'] == VERSION, 'Outdated macOS bundle')
    require(bool(info.get('NSAudioCaptureUsageDescription')), 'Missing system-audio privacy description')
    require(run('lipo', '-archs', app/'Contents/MacOS/Luma') == 'arm64', 'Unexpected macOS architecture')
    run('codesign', '--verify', '--deep', '--strict', app)
    resources = app/'Contents/Resources/Effects'
    require({p.name for p in resources.glob('*.metal')} == {e['shader']+'.metal' for e in effects}, 'Incorrect Metal resources')
    for effect in effects:
        name = effect['shader']+'.metal'
        require((resources/name).read_bytes() == (ROOT/'apple/Resources/Effects'/name).read_bytes(), f'Stale Metal resource: {name}')
    apks, windows, checks = [], [], {}
    if args.platform == 'all':
        properties = dict(line.split('=', 1) for line in (ROOT/'android/local.properties').read_text().splitlines() if '=' in line)
        sdk = Path(os.environ.get('ANDROID_HOME', properties['sdk.dir']))
        ndk = Path(os.environ.get('ANDROID_NDK_HOME', properties.get('ndk.dir', '')))
        apks = sorted((ROOT/'dist/android').glob('*.apk'))
        require(len(apks) == 2, 'Expected Debug and development Release APKs')
        checks = {p.name: validate_apk(p, effects, sdk, ndk) for p in apks}
        expected_windows = {f'光影动效-Windows-{arch}{suffix}.exe': label
                            for arch, label in (('arm64', 'ARM64'), ('x86', 'x86'))
                            for suffix in ('', '-安装包')}
        windows = sorted((ROOT/'dist/windows').glob('*.exe'))
        require({path.name for path in windows} == set(expected_windows),
                'Expected ARM64 and x86 Windows applications and installers')
        for path in windows:
            architecture = expected_windows[path.name]
            checks[path.name] = {'architecture': architecture,
                                 'imports': validate_windows(path, architecture)}
    # ditto preserves bundle permissions. UTF-8 ZIP names also survive non-Mac transfer tools.
    target_app = out/app.name
    if target_app.exists():
        shutil.rmtree(target_app)
    run('ditto', app, target_app)
    # Finder displays the bundle directory timestamp; ditto preserves the
    # executable's build timestamp, so mark the delivered bundle as packaged now.
    os.utime(target_app, None)
    app_zip = out/f'光影动效-macOS-arm64-{VERSION}.zip'
    with zipfile.ZipFile(app_zip, 'w', zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(target_app.rglob('*')):
            if path.is_file():
                archive.write(path, path.relative_to(out).as_posix())
    with tempfile.TemporaryDirectory(prefix='luma-package-check-') as temporary:
        run('ditto', '-x', '-k', app_zip, temporary)
        extracted = Path(temporary)/app.name
        require(os.access(extracted/'Contents/MacOS/Luma', os.X_OK), 'ZIP lost executable permission')
        run('codesign', '--verify', '--deep', '--strict', extracted)
    files = [app_zip]
    for source in apks+windows:
        target = out/source.name
        shutil.copy2(source, target)
        files.append(target)
    # Preserve relative paths so the exported documents' links still resolve.
    for relative in (
        'README.md', 'docs/ARCHITECTURE.md', 'docs/RELEASE.md',
        'design/effects/特效需求.md', 'design/effects/信号采集说明.md',
        'design/effects/breathing-ring.shader', 'design/effects/aurora.shader', 'design/effects/halo-3d.shader',
    ):
        target = out/'文档'/relative
        target.parent.mkdir(parents=True, exist_ok=True)
        source = ROOT/relative
        shutil.copy2(source, target)
        files.append(target)
    source_zip = out/f'光影动效-源码-{VERSION}.zip'
    source_archive(source_zip)
    files.append(source_zip)
    manifest = {
        'version': VERSION, 'platform': args.platform, 'date': date.today().isoformat(), 'project': str(ROOT),
        'architecture': 'ARM64 (macOS, Android); ARM64 and x86 (Windows)' if windows else 'ARM64',
        'effects': effects, 'validation': checks,
        'macos': 'Ad-hoc signed. This export verifies bundle version, ARM64 architecture, current Metal resources, signature and ZIP permissions. Runtime verification status is recorded in docs/RELEASE.md.',
        'audio_dsp_tests': 'Tests cover 44.1/48/96 kHz bands, spectrum, onset, sustained tones, silence, invalid PCM, anti-phase stereo and 48-byte Metal ABI. This exporter does not run tests; see docs/RELEASE.md for recorded results.',
        'system_audio': 'Core Audio private process tap; macOS 14.2+; local analysis only. Permission and real captured audio not yet verified.',
        'android': 'Current Debug and development-signed Release APKs validated and included. Audio capture is not implemented; device runtime verification pending.' if apks else 'Not included in this macOS-only export. Audio capture is not implemented.',
        'windows': 'Current ARM64 and x86 applications and per-user installers validated and included. Audio capture is not implemented; device runtime verification pending.' if windows else 'Not included in this macOS-only export. Audio capture is not implemented.',
        'ios': 'Not included by this exporter. The separately supplied unsigned device xcarchive requires Apple development signing and a provisioning profile before an installable IPA can be exported.',
        'performance': 'No measured frame-time results yet.',
        'superseded': ['光影动效-macOS-arm64.pkg (old version; excluded from this release)'],
        'app_bundle': {'name': target_app.name, 'executable_sha256': sha(target_app/'Contents/MacOS/Luma')},
        'files': [{'name': p.relative_to(out).as_posix(), 'bytes': p.stat().st_size, 'sha256': sha(p)} for p in files]
    }
    (out/'光影动效-交付清单.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2)+'\n')
    print(f'Exported {VERSION}: {len(effects)} effects, {len(files)} files and macOS app bundle to {out}')


if __name__ == '__main__':
    main()
