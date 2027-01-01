#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
stage=$(mktemp -d "$PWD/build/image.XXXXXX")
ditto 'build/Halation Utils.app' "$stage/Halation Utils.app"
ln -s /Applications "$stage/Applications"
codesign --verify --strict --deep "$stage/Halation Utils.app"
hdiutil create -ov -volname "Halation Utils" -srcfolder "$stage" -fs HFS+ -format UDZO "build/Halation Utils.dmg"
hdiutil verify "build/Halation Utils.dmg"
