#!/bin/bash
# A real device IPA needs a development profile containing the test iPhone.
set -euo pipefail
BASE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(dirname "$BASE")"
if [ -z "${TEAM_ID:-}" ]; then
 echo 'Set TEAM_ID to your Xcode signing team, then run this script again.' >&2
 exit 1
fi
ARCHIVE="$BASE/build/Luma-iOS.xcarchive"
EXPORT="$BASE/build/ios-device-export"
mkdir -p "$EXPORT" "$ROOT/dist/ios"
LUMA_TEAM_ID="$TEAM_ID" python3 - "$EXPORT/ExportOptions.plist" <<'PYCODE'
import os,plistlib,sys
with open(sys.argv[1],'wb') as f:
 plistlib.dump({'method':'debugging','signingStyle':'automatic','teamID':os.environ['LUMA_TEAM_ID'],'stripSwiftSymbols':True,'manageAppVersionAndBuildNumber':False},f)
PYCODE
xcodebuild -project "$BASE/Luma.xcodeproj" -scheme Luma-iOS -configuration Release \
 -destination 'generic/platform=iOS' -derivedDataPath "$BASE/build/XcodeDerivedData" \
 -archivePath "$ARCHIVE" -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM_ID" \
 CODE_SIGN_STYLE=Automatic archive
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
 -exportOptionsPlist "$EXPORT/ExportOptions.plist" -allowProvisioningUpdates
IPA="$(find "$EXPORT" -maxdepth 1 -name '*.ipa' -print -quit)"
test -n "$IPA"
VERIFY="$EXPORT/verify"
# Files left by an older export would fail the seal check below.
rm -rf "$VERIFY"
mkdir -p "$VERIFY"
unzip -oq "$IPA" -d "$VERIFY"
APP="$(find "$VERIFY/Payload" -maxdepth 1 -name '*.app' -print -quit)"
test -f "$APP/embedded.mobileprovision"
codesign --verify --deep --strict "$APP"
cp "$IPA" "$ROOT/dist/ios/光影动效-iOS-arm64-development.ipa"
echo "Exported signed device IPA: $ROOT/dist/ios/光影动效-iOS-arm64-development.ipa"
