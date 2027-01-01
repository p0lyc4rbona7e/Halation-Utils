#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -module-cache-path "$PWD/build/cache" -swift-version 5 -target "$(uname -m)-apple-macos26.0" Sources/Dock.swift Sources/DockLens.swift Sources/HaloPlaceholder.swift Sources/DockSettingsPreview.swift Sources/SpaceWindows.swift Sources/Overlay.swift Tests/main.swift -o build/layout-tests
build/layout-tests
