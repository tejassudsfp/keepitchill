#!/bin/bash
# Builds Keep It Chill.app into ./build. Pass --install to copy it to ~/Applications and launch it.
# Set UNIVERSAL=1 to build for both Apple silicon and Intel (used by scripts/release.sh).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/KeepItChill.app"
ARCH_FLAGS=()
[[ "${UNIVERSAL:-}" == 1 ]] && ARCH_FLAGS=(--arch arm64 --arch x86_64)
echo "▸ Compiling (release${ARCH_FLAGS:+, universal})…"
swift build -c release "${ARCH_FLAGS[@]}"
BIN="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)/KeepItChill"

if [[ ! -f build/AppIcon.icns ]]; then
  echo "▸ Rendering icon…"
  mkdir -p build/AppIcon.iconset
  swift scripts/make-icon.swift build/icon-1024.png
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon-1024.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) build/icon-1024.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

echo "▸ Assembling ${APP}…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/KeepItChill"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "✓ Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Applications/KeepItChill.app"
  mkdir -p "$HOME/Applications"
  pkill -x KeepItChill 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  open "$DEST"
  echo "✓ Installed to $DEST and launched. Look for the snowflake in your menu bar."
fi
