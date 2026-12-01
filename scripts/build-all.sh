#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ -f "$ROOT/build/toolchains/toolchain-paths.env" ]; then source "$ROOT/build/toolchains/toolchain-paths.env"; fi
python3 "$ROOT/scripts/generate-shaders.py"
"$ROOT/apple/scripts/build-macos.sh"
"$ROOT/android/scripts/build.sh"
python3 "$ROOT/windows/scripts/build-cross.py"
if [ -n "${TEAM_ID:-}" ]; then "$ROOT/apple/scripts/export-ios-device.sh"; else
 echo 'iOS device export pending: set TEAM_ID after configuring Xcode Apple account and test iPhone.'
fi
