#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo "Build on macOS 15+ with Xcode 16+."; exit 1; fi
swift build -c release
BIN="$(swift build -c release --show-bin-path)"
APP="$PWD/dist/Snapuccino.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Snapuccino" "$APP/Contents/MacOS/Snapuccino"
cp Assets/Info.plist "$APP/Contents/Info.plist"
cp Assets/Snapuccino.png "$APP/Contents/Resources/Snapuccino.png"
ICONSET="$(mktemp -d)/Snapuccino.iconset"
mkdir "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Assets/Snapuccino.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size*2))
  sips -z "$double" "$double" Assets/Snapuccino.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Snapuccino.icns"
rm -rf "$(dirname "$ICONSET")"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "Built: $APP"
if [[ "${1:-}" == "--dmg" ]]; then
  hdiutil create -volname Snapuccino -srcfolder "$APP" -ov -format UDZO "$PWD/dist/Snapuccino.dmg"
fi
