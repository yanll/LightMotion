#!/bin/bash
set -euo pipefail
BASE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(dirname "$BASE")"
python3 "$ROOT/scripts/background_asset.py"
# Kotlin 1.9's command argument escaping breaks on some Unicode project paths.
# Build an exact source copy in an ASCII temporary directory, then export artifacts.
STAGE="$(mktemp -d /tmp/luma-android.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT
rsync -a --exclude build --exclude .gradle --exclude debug.keystore "$BASE/" "$STAGE/"
if [ -z "${JAVA_HOME:-}" ]; then export JAVA_HOME="$(/usr/libexec/java_home -v 17)"; fi
if [ -f "$HOME/.android/debug.keystore" ]; then cp "$HOME/.android/debug.keystore" "$STAGE/debug.keystore"; else
 "$JAVA_HOME/bin/keytool" -genkeypair -keystore "$STAGE/debug.keystore" -storepass android -alias androiddebugkey -keypass android -dname 'CN=Android Debug,O=Android,C=US' -keyalg RSA -keysize 2048 -validity 10000
fi
mkdir -p "$ROOT/build/android-gradle-home" "$ROOT/dist/android"
export GRADLE_USER_HOME="${GRADLE_USER_HOME:-$ROOT/build/android-gradle-home}"
(cd "$STAGE" && ./gradlew --no-daemon --console plain assembleDebug assembleRelease)
cp "$STAGE/app/build/outputs/apk/debug/app-debug.apk" "$ROOT/dist/android/光影动效-android-arm64-debug.apk"
SDK="${ANDROID_HOME:-$(sed -n 's/^sdk.dir=//p' "$BASE/local.properties") }"
SDK="${SDK% }"
APKSIGNER="$(find "$SDK/build-tools" -name apksigner | sort | tail -1)"
"$APKSIGNER" sign --ks "$STAGE/debug.keystore" --ks-pass pass:android --key-pass pass:android --out "$ROOT/dist/android/光影动效-android-arm64-dev-release.apk" "$STAGE/app/build/outputs/apk/release/app-release-unsigned.apk"
"$APKSIGNER" verify "$ROOT/dist/android/光影动效-android-arm64-dev-release.apk"
echo "Development-signed release APK: $ROOT/dist/android"
