#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

app="$PWD/build/Vanish Cam.app"
arch="$(uname -m)"
mkdir -p "$app/Contents/MacOS" build/module-cache
xcrun swiftc -O -swift-version 5 -target "$arch-apple-macosx14.0" \
    -module-name VanishCam -module-cache-path "$PWD/build/module-cache" \
    Sources/*.swift -o "$app/Contents/MacOS/VanishCam"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign - --identifier local.vanishcam.studio "$app"
printf 'Built %s\n' "$app"
