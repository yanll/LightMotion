#!/bin/bash
# Compile ARM64 device code only. This does not produce a falsely installable unsigned IPA.
set -euo pipefail
BASE="$(cd "$(dirname "$0")/.." && pwd)"
xcodebuild -project "$BASE/Luma.xcodeproj" -scheme Luma-iOS -configuration Release \
 -destination 'generic/platform=iOS' -derivedDataPath "$BASE/build/XcodeDerivedData" \
 CODE_SIGNING_ALLOWED=NO build
