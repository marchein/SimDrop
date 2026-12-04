#!/bin/bash
# Builds SimDrop in release mode and wraps it into build/SimDrop.app
# Usage: ./scripts/make-app.sh                       ad-hoc signed, version 1.0.0
#        VERSION=1.2.0 ./scripts/make-app.sh
#        SIGN_IDENTITY="Developer ID Application: Marc Hein (TEAMID)" ./scripts/make-app.sh
#          -> signed with Developer ID + Hardened Runtime, ready for ./scripts/notarize.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/SimDrop.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/SimDrop" "$APP/Contents/MacOS/SimDrop"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>SimDrop</string>
    <key>CFBundleIdentifier</key><string>cx.hein.SimDrop</string>
    <key>CFBundleName</key><string>SimDrop</string>
    <key>CFBundleDisplayName</key><string>SimDrop</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP"
    echo "Done (ad-hoc signed): $APP"
else
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
    codesign --verify --strict --verbose=2 "$APP"
    echo "Done (signed with $SIGN_IDENTITY): $APP"
fi
