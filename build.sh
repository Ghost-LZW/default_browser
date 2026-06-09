#!/bin/bash
# Build LinkCatcher.app from source using swiftc (no Xcode required).
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="LinkCatcher"
BUILD_DIR="build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
RES_DIR="$APP_BUNDLE/Contents/Resources"

echo "==> Cleaning"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RES_DIR"

echo "==> Compiling Swift sources"
swiftc \
    -O \
    -framework AppKit \
    -framework CoreServices \
    -framework UserNotifications \
    -o "$MACOS_DIR/$APP_NAME" \
    Sources/main.swift

echo "==> Copying Info.plist"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"

# A PkgInfo file makes LaunchServices happier about treating us as an app.
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

echo "==> Ad-hoc code signing"
codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || {
    echo "   (codesign failed or unavailable; app may still run unsigned)"
}

echo "==> Registering with LaunchServices"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"
ABS_BUNDLE="$(cd "$BUILD_DIR" && pwd)/$APP_NAME.app"
"$LSREGISTER" -f "$ABS_BUNDLE" 2>/dev/null || true

echo ""
echo "Built: $ABS_BUNDLE"
echo "Run:   open \"$ABS_BUNDLE\""
echo "Then set it as default browser from its menu bar icon."
