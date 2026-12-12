#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="dist/${TARGET_NOTE_RELEASE_DIR:-}"
APP="${OUT%/}/Target Note 2.app"
codesign --verify --strict "$APP"
VER=$(plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist")
BUILD=$(plutil -extract CFBundleVersion raw -o - "$APP/Contents/Info.plist")
IMAGE="${OUT%/}/Target-Note-$VER-$BUILD-arm64.dmg"
STAGING=$(mktemp -d "build/dmg-XXXXXXXX")
trap 'rm -rf "$STAGING"' EXIT
cp -cR "$APP" "$STAGING/" || ditto "$APP" "$STAGING/Target Note 2.app"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname 'Target Note 2' -srcfolder "$STAGING" -format UDZO -fs HFS+ -ov -o "$IMAGE"
if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --timestamp --force --sign "$DEVELOPER_ID" "$IMAGE"
fi
hdiutil verify "$IMAGE"
