#!/bin/bash
set -euo pipefail
BASE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(dirname "$BASE")"
python3 "$ROOT/scripts/background_asset.py" --apple-only
BUILD="$BASE/build/macos"
APP="$ROOT/dist/macos/光影动效.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BUILD/cache" "$ROOT/dist/macos"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
for ARCH in arm64; do
 xcrun swiftc -O -whole-module-optimization -swift-version 5 -module-cache-path "$BUILD/cache" -sdk "$SDK" -target "$ARCH-apple-macos13.0" -parse-as-library "$BASE"/Shared/*.swift "$BASE"/Shared/Effects/*.swift "$BASE"/Shared/Audio/*.swift "$BASE"/macOS/*.swift "$BASE"/macOS/UI/*.swift "$BASE"/macOS/Audio/*.swift -o "$BUILD/Luma-$ARCH" -framework AppKit -framework Metal -framework MetalKit -framework QuartzCore -framework CoreAudio -framework Accelerate
done
cp "$BUILD/Luma-arm64" "$APP/Contents/MacOS/Luma"
cp "$BASE/macOS/Info.plist" "$APP/Contents/Info.plist"
cp "$BASE/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
# Recreate resource folders so files removed from the source tree never linger in the bundle.
rm -rf "$APP/Contents/Resources/Effects" "$APP/Contents/Resources/Background"
mkdir -p "$APP/Contents/Resources/Effects" "$APP/Contents/Resources/Background"
cp "$BASE/Resources/Background/"*.rgba "$APP/Contents/Resources/Background/"
cp "$BASE/Resources/Effects/"*.metal "$APP/Contents/Resources/Effects/"
codesign --force --sign - "$APP"
# Refresh the bundle root timestamp for Finder and archive consumers.
touch "$APP"
# Optional component installer; the default deliverable is the app bundle.
if [ "${BUILD_PKG:-0}" = 1 ]; then
 pkgbuild --component "$APP" --install-location /Applications "$ROOT/dist/macos/光影动效-macOS-arm64.pkg"
fi
ditto -c -k --keepParent "$APP" "$ROOT/dist/macos/光影动效-macOS-arm64.zip"
echo "Built: $ROOT/dist/macos"
