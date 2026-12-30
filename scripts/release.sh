#!/bin/bash
# Builds a universal SwitchCLO.app, signs it with a secure timestamp, has Apple notarize it
# and packs dist/SwitchCLO-<version>.dmg. NOTARY_PROFILE names a keychain profile made by
# "xcrun notarytool store-credentials".
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="SwitchCLO"
HOOK_NAME="switchclo-hook"
SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application}"
NOTARY_PROFILE="${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool keychain profile}"
ARCHS=(--arch arm64 --arch x86_64)

cd "$ROOT"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)"
DMG="$ROOT/dist/$APP_NAME-$VERSION.dmg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/image/$APP_NAME.app"

swift build -c release "${ARCHS[@]}"
BIN_DIR="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp "$BIN_DIR/$HOOK_NAME" "$APP/Contents/MacOS/$HOOK_NAME"
codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP/Contents/MacOS/$HOOK_NAME"
codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"

# The app is notarized and stapled on its own first, so that it also passes Gatekeeper
# offline after being copied out of the disk image.
ditto -c -k --keepParent "$APP" "$WORK/app.zip"
xcrun notarytool submit "$WORK/app.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"

ln -s /Applications "$WORK/image/Applications"
mkdir -p "$ROOT/dist"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$WORK/image" -ov -format UDZO "$DMG" >/dev/null
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"

spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "Built $DMG"
shasum -a 256 "$DMG"
