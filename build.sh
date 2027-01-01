#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/Halation Utils.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp App.icns "$app/Contents/Resources/"
swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 -target "$(uname -m)-apple-macos26.0" Sources/*.swift -o "$app/Contents/MacOS/HalationUtils"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
