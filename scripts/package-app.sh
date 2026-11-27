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

# Notification Center looks up the icon from a compiled asset catalog,
# not from the loose .icns alone. Finder and the Dock can still use the icns.
CATALOG_BUILD="$(mktemp -d)"
trap 'rm -rf "$CATALOG_BUILD"' EXIT
mkdir -p "$CATALOG_BUILD/Assets.xcassets/AppIcon.appiconset"
cp "Resources/Assets.xcassets/Contents.json" "$CATALOG_BUILD/Assets.xcassets/"
cp "Resources/Assets.xcassets/AppIcon.appiconset/Contents.json" \
  "$CATALOG_BUILD/Assets.xcassets/AppIcon.appiconset/"
iconutil -c iconset "Resources/AppIcon.icns" -o "$CATALOG_BUILD/AppIcon.iconset"
cp "$CATALOG_BUILD/AppIcon.iconset/"*.png "$CATALOG_BUILD/Assets.xcassets/AppIcon.appiconset/"
if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool "$CATALOG_BUILD/Assets.xcassets" \
    --compile "$APP/Contents/Resources" \
    --platform macosx \
    --minimum-deployment-target 14.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "$CATALOG_BUILD/partial.plist" >/dev/null
  if [[ -f "$APP/Contents/Resources/Assets.car" ]]; then
    /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$APP/Contents/Info.plist" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
  fi
fi

# Ad-hoc signature so macOS treats this as a stable local app.
codesign --force --sign - --identifier "local.resourceguard.monitor" "$APP"

echo "Packaged $(pwd)/$APP"
