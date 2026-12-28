#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
APP="$PWD/dist/Frontdrop.app"
ICONSET="$PWD/packaging/Frontdrop.iconset"
swift scripts/make-icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o packaging/Frontdrop.icns
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Keep investigation captures in the source repository, including on rebuilds.
rm -rf "$APP/Contents/Resources/evidence"
SDK_PATH="${FRONTDROP_SDK_PATH:-$(xcrun --show-sdk-path)}"
# The preview 27 SDK needs SwiftUI macro plugins absent from CommandLineTools.
if [[ "$(xcrun --show-sdk-version)" == 27* ]] && [ -z "${FRONTDROP_SDK_PATH:-}" ] && [ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]; then
    SDK_PATH=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
compiler_options=()
sparkle=""
if [ -n "${FRONTDROP_UPDATE_PUBLIC_KEY:-}" ]; then
    python3 -c 'import base64, os, sys; sys.exit(0 if len(base64.b64decode(os.environ["FRONTDROP_UPDATE_PUBLIC_KEY"], validate=True)) == 32 else "Invalid Sparkle public key")'
    sparkle=$(bash scripts/fetch-sparkle.sh)
    compiler_options=(-D FRONTDROP_SPARKLE -F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
fi
swiftc -sdk "$SDK_PATH" -O -whole-module-optimization -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos14.0" ${compiler_options[@]+"${compiler_options[@]}"} Sources/Frontdrop/*.swift -o "$APP/Contents/MacOS/Frontdrop"
cp Sources/Frontdrop/Resources/* "$APP/Contents/Resources/"
if [ -f docs/Evidence.md ]; then
    cp docs/Evidence.md docs/Artwork.md "$APP/Contents/Resources/"
fi
if [ -f packaging/Frontdrop.icns ]; then cp packaging/Frontdrop.icns "$APP/Contents/Resources/"; fi
cp packaging/Info.plist "$APP/Contents/Info.plist"
./scripts/build-screensaver.sh
# Replace the complete nested bundle so old signed resources cannot linger.
if [ -d "$APP/Contents/Resources/Frontdrop.saver" ]; then
    python3 - "$APP/Contents/Resources/Frontdrop.saver" <<'PY'
import shutil, sys
shutil.rmtree(sys.argv[1])
PY
fi
ditto dist/Frontdrop.saver "$APP/Contents/Resources/Frontdrop.saver"
framework="$APP/Contents/Frameworks/Sparkle.framework"
license="$APP/Contents/Resources/Sparkle-LICENSE.txt"
if [ -d "$framework" ]; then rm -rf "$framework"; fi
rm -f "$license"
if [ -n "$sparkle" ]; then
    mkdir -p "$APP/Contents/Frameworks"
    ditto "$sparkle/Sparkle.framework" "$framework"
    cp "$sparkle/LICENSE" "$license"
    plist="$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :SUFeedURL string https://github.com/Qu4rk/Frontdrop/releases/latest/download/appcast.xml" "$plist"
    /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $FRONTDROP_UPDATE_PUBLIC_KEY" "$plist"
    for key in SUVerifyUpdateBeforeExtraction SURequireSignedFeed SURequireFeedBundleIdentifier; do
        /usr/libexec/PlistBuddy -c "Add :$key bool true" "$plist"
    done
    for key in SUEnableAutomaticChecks SUAllowsAutomaticUpdates SUAllowsPackageUpdates SUAllowsKeyRotationBeforeExtraction SUShowReleaseNotes; do
        /usr/libexec/PlistBuddy -c "Add :$key bool false" "$plist"
    done
fi
# Both embedded bundles are already signed. Seal the outer app without replacing their signatures.
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
printf 'Built %s\n' "$APP"
