#!/bin/bash
# Builds a signed, notarized DMG of Keep It Chill for distribution.
#
# Needs a "Developer ID Application" certificate in the keychain and a notarytool
# credentials profile, created once with:
#   xcrun notarytool store-credentials keepitchill --apple-id <Apple ID> --team-id <Team ID>
# Override the profile name with NOTARY_PROFILE, or the certificate with SIGN_IDENTITY.
# Pass --skip-notarize to build and sign without notarizing.
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-keepitchill}"
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"' || true)}"
[[ -n "$IDENTITY" ]] || { echo "✗ No Developer ID Application certificate in the keychain."; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
NOTARIZE=1
[[ "${1:-}" == "--skip-notarize" ]] && NOTARIZE=0

OUT="build/release"
APP="$OUT/Keep It Chill.app"
DMG="$OUT/KeepItChill-$VERSION.dmg"

notarize() {
  echo "▸ Notarizing $(basename "$1") (usually a few minutes)…"
  local log; log=$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1) || true
  echo "$log" | grep -E "^\s*(id|status):" | sed 's/^ */  /' | awk '!seen[$0]++'
  if ! grep -q "status: Accepted" <<<"$log"; then
    local id; id=$(awk '/^ *id:/ {print $2; exit}' <<<"$log")
    echo "✗ Notarization failed."
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$PROFILE"
    exit 1
  fi
}

UNIVERSAL=1 ./scripts/build.sh

echo "▸ Signing with ${IDENTITY}…"
rm -rf "$OUT" && mkdir -p "$OUT"
cp -R build/KeepItChill.app "$APP"
codesign --force --options runtime --timestamp \
  --entitlements Resources/KeepItChill.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"

if [[ $NOTARIZE == 1 ]]; then
  ditto -c -k --keepParent "$APP" "$OUT/app.zip"
  notarize "$OUT/app.zip"
  rm "$OUT/app.zip"
  xcrun stapler staple -q "$APP"
fi

echo "▸ Packaging ${DMG}…"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Keep It Chill" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

if [[ $NOTARIZE == 1 ]]; then
  notarize "$DMG"
  xcrun stapler staple -q "$DMG"
  spctl --assess --type open --context context:primary-signature "$DMG"
  # A fixed-name copy, so releases/latest/download/KeepItChill.dmg (the README's
  # download button) always points at the newest release.
  cp "$DMG" "$OUT/KeepItChill.dmg"
  echo "✓ $DMG is signed, notarized and ready to ship."
  echo "  Upload both $DMG and $OUT/KeepItChill.dmg to the GitHub release."
else
  echo "✓ $DMG is signed (not notarized)."
fi
