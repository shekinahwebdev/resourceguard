#!/bin/bash
# Builds a local menu-bar app bundle. No network, no extra dependencies.
set -euo pipefail

cd "$(dirname "$0")/.."

swift build -c release --product ResourceGuard
BIN_DIR="$(swift build -c release --show-bin-path)"
APP="dist/ResourceGuard.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ResourceGuard" "$APP/Contents/MacOS/ResourceGuard"
cp "Resources/Info.plist" "$APP/Contents/Info.plist"
cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "Resources/Credits.html" "$APP/Contents/Resources/Credits.html"
chmod +x "$APP/Contents/MacOS/ResourceGuard"

# Ad-hoc signature so macOS treats this as a stable local app.
codesign --force --sign - --identifier "local.resourceguard.monitor" "$APP"

echo "Packaged $(pwd)/$APP"
