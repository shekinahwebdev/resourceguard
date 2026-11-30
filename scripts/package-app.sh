#!/bin/bash
# Builds a release ResourceGuard.app bundle for normal macOS launch.
# Usage: ./scripts/package-app.sh [--open]
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ ! -f Resources/AppIcon.icns ]]; then
  echo "Resources/AppIcon.icns is missing. Run: swift scripts/make-brand-assets.swift" >&2
  exit 1
fi

swift build -c release --product ResourceGuard
BIN_DIR="$(swift build -c release --show-bin-path)"
mkdir -p build
APP="build/ResourceGuard.app"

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
  if [[ ! -f "$APP/Contents/Resources/Assets.car" ]]; then
    echo "error: actool did not produce Assets.car; notification banners need this catalog." >&2
    exit 1
  fi
  /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
else
  echo "warning: actool not available; install Xcode so Notification Center can use the app icon." >&2
fi

# Ad-hoc signature so macOS treats this as a stable local app.
codesign --force --deep --sign - --identifier "local.resourceguard.monitor" "$APP"

echo "Built $(pwd)/$APP"
echo "Open with: open \"$APP\""
if [[ "${1:-}" == "--open" ]]; then
  open "$APP"
fi
