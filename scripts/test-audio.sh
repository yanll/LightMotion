#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p build/verification apple/build/macos/cache
COMMON=(apple/Shared/Audio/*.swift apple/Shared/EffectRenderer.swift apple/Shared/Effects/*.swift)
FLAGS=(-O -swift-version 5 -module-cache-path apple/build/macos/cache -framework MetalKit -framework AppKit -framework Accelerate -framework CoreAudio)
xcrun swiftc "${FLAGS[@]}" "${COMMON[@]}" apple/macOS/Audio/SpectrumAnalyzer.swift apple/macOS/Audio/PCMBuffer.swift tests/AudioAnalyzerTests.swift -o build/verification/audio-tests
./build/verification/audio-tests
xcrun swiftc "${FLAGS[@]}" "${COMMON[@]}" tests/MetalAudioTests.swift -o build/verification/metal-audio-tests
./build/verification/metal-audio-tests "$ROOT"
