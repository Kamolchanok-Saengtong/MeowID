#!/bin/bash
# Builds, signs (ad hoc) and opens dist/FacePeek.app. Use --no-open to only build.
set -euo pipefail
cd "$(dirname "$0")"
OPEN=1
case "${1:-}" in
  "") ;;
  --no-open) OPEN=0 ;;
  *) echo "Unknown option: $1 (use --no-open)" >&2; exit 1 ;;
esac

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
APP="$PWD/dist/FacePeek.app"
if pkill -f "$APP/Contents/MacOS/FacePeek"; then sleep 1; fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/FacePeek" "$APP/Contents/MacOS/FacePeek"
xcrun coremlcompiler compile Models/SFace.mlpackage "$APP/Contents/Resources" >/dev/null
cp Models/SFace-LICENSE.txt "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>FacePeek</string>
  <key>CFBundleIdentifier</key><string>com.facepeek.app</string>
  <key>CFBundleName</key><string>FacePeek</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCameraUsageDescription</key><string>FacePeek looks for your face. Everything stays on this Mac and nothing is recorded.</string>
</dict>
</plist>
PLIST
plutil -lint -s "$APP/Contents/Info.plist"
xattr -cr "$APP"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built: $APP"
if [ "$OPEN" = 1 ]; then open "$APP"; fi
