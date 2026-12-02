#!/bin/bash
# Builds "Desk Buddy.app", installs it to ~/Applications and starts it.
#   ./build.sh               build, install, start
#   ./build.sh --no-install  build only (build/Desk Buddy.app)
#   ./build.sh --dev         quick build for this Mac's processor only, not installed
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Desk Buddy.app"
DEST="$HOME/Applications/Desk Buddy.app"

mkdir -p build
if [ ! -f build/AppIcon.icns ]; then
  rm -rf build/AppIcon.iconset
  swift tools/make_icon.swift Art/hero.png build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Universal binary: runs on Apple Silicon and Intel Macs, macOS 14.0 or newer.
SOURCES=()
while IFS= read -r file; do SOURCES+=("$file"); done < <(find Sources -name '*.swift' | sort)
if [[ " $* " == *" --dev "* ]]; then
  # Quick build for this Mac only; never installed.
  swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" "${SOURCES[@]}" -o "$APP/Contents/MacOS/DeskBuddy"
else
  for ARCH in arm64 x86_64; do
    swiftc -O -swift-version 5 -target "$ARCH-apple-macos14.0" "${SOURCES[@]}" -o "build/DeskBuddy-$ARCH"
  done
  lipo -create -output "$APP/Contents/MacOS/DeskBuddy" build/DeskBuddy-arm64 build/DeskBuddy-x86_64
fi
cp Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/Buddy "$APP/Contents/Resources/Buddy"
codesign --force --sign - "$APP"

if [[ " $* " != *" --no-install "* && " $* " != *" --dev "* ]]; then
  pkill -x DeskBuddy 2>/dev/null || true
  sleep 0.5
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  open "$DEST"
  echo "Installed and started: $DEST"
fi
