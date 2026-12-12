#!/usr/bin/env bash
set -euo pipefail

# Builds Target Note 2.app natively on Apple Silicon using Flutter Assemble + SwiftC
# (works even with CommandLineTools alone, without requiring full Xcode.app).
# Default includes the offline runtime. Pass --lite to use a separate Page OCR installation.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FLUTTER_BIN="${FLUTTER_BIN:-flutter}"
BUNDLE_OCR=1
EXTERNAL_FORMULA=0
PAGE_OCR_APP="$ROOT/../Page OCR/build/Page-OCR-1.4.44-preview/Page OCR.app"

for arg in "$@"; do
  if [[ "$arg" == "--bundle-ocr" ]]; then
    BUNDLE_OCR=1
  elif [[ "$arg" == "--external-formula" ]]; then
    EXTERNAL_FORMULA=1
  elif [[ "$arg" == "--lite" ]]; then
    BUNDLE_OCR=0
  else
    PAGE_OCR_APP="$arg"
  fi
done

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"
cd "$ROOT"

STAGE="$ROOT/build/macos_direct"
mkdir -p "$STAGE" "$ROOT/macos/Flutter/ephemeral"

"$FLUTTER_BIN" assemble --no-version-check \
  --output="$STAGE/" \
  -dTargetPlatform=darwin \
  -dTargetFile=lib/main.dart \
  -dBuildMode=release \
  -dDartDefines="$(printf 'TARGET_NOTE_UPDATE_URL=%s' "${TARGET_NOTE_UPDATE_URL-https://raw.githubusercontent.com/targetmathematics01/target-note-2-downloads/main/update.json}" | base64 | tr -d '\n')" \
  -dConfiguration=Release \
  -dDarwinArchs=arm64 \
  -dTreeShakeIcons=true \
  --build-inputs="$ROOT/macos/Flutter/ephemeral/FlutterInputs.xcfilelist" \
  --build-outputs="$ROOT/macos/Flutter/ephemeral/FlutterOutputs.xcfilelist" \
  release_macos_bundle_flutter_assets

OUT="$ROOT/dist/${TARGET_NOTE_RELEASE_DIR:-}"
APP="${OUT%/}/Target Note 2.app"
if pgrep -f -x "$APP/Contents/MacOS/TargetNote" >/dev/null; then
  echo "Close the running app first or set TARGET_NOTE_RELEASE_DIR to a new subfolder." >&2
  exit 1
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"

ditto "$STAGE/FlutterMacOS.framework" "$APP/Contents/Frameworks/FlutterMacOS.framework"
ditto "$STAGE/App.framework" "$APP/Contents/Frameworks/App.framework"

swiftc -O -parse-as-library \
  -target arm64-apple-macosx13.0 \
  -F "$APP/Contents/Frameworks" \
  -framework Cocoa \
  -framework FlutterMacOS \
  -framework PDFKit \
  -framework UniformTypeIdentifiers \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "$ROOT/macos/Runner/AppDelegate.swift" \
  "$ROOT/macos/Runner/MainFlutterWindow.swift" \
  "$ROOT/macos/Flutter/GeneratedPluginRegistrant.swift" \
  -o "$APP/Contents/MacOS/TargetNote"

ICON_SRC="$ROOT/assets/app_icon_macos_1024.png"
if [[ ! -f "$ICON_SRC" ]]; then
  ICON_SRC="$ROOT/assets/logo.png"
fi
if [[ -f "$ICON_SRC" ]]; then
  ICONSET="$STAGE/AppIcon.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  for sz in 16 32 128 256 512; do
    sips -z "$sz" "$sz" "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null 2>&1 || true
    dbl=$((sz * 2))
    sips -z "$dbl" "$dbl" "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null 2>&1 || true
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || true
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>Target Note 2</string>
  <key>CFBundleExecutable</key>
  <string>TargetNote</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>Record narration when you choose a lesson with audio.</string>
  <key>CFBundleIdentifier</key>
  <string>com.targetmathematics.targetNote.v2</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Target Note 2</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>2.0.0</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key>
      <string>Target Note Notebook (.tmnotes)</string>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>tmnotes</string>
      </array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key>
      <string>PDF Document</string>
      <key>CFBundleTypeRole</key>
      <string>Viewer</string>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>pdf</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

RELEASE=$(awk '/^version:/ {print $2; exit}' pubspec.yaml)
plutil -replace CFBundleShortVersionString -string "${RELEASE%+*}" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${RELEASE##*+}" "$APP/Contents/Info.plist"

if [[ "$BUNDLE_OCR" -eq 1 && -d "$PAGE_OCR_APP/Contents/Resources" ]]; then
  RUNTIME="$APP/Contents/Resources/PageOCRRuntime"
  mkdir -p "$RUNTIME"
  for part in Resources Helpers; do
    cp -cR "$PAGE_OCR_APP/Contents/$part" "$RUNTIME/$part" || ditto "$PAGE_OCR_APP/Contents/$part" "$RUNTIME/$part"
  done
  if [[ "$EXTERNAL_FORMULA" -eq 1 ]]; then
    python3 scripts/external_formula.py "$RUNTIME/Resources" "${OUT%/}/Target-Note-${RELEASE%+*}-${RELEASE##*+}-Mac-Formula-Optional.zip"
  fi
  echo "Bundled offline Page OCR runtime inside $APP"
fi

cp LICENSE THIRD_PARTY_NOTICES.md MODEL-TERMS.md "$APP/Contents/Resources/"
cp -R licenses "$APP/Contents/Resources/"

# Remove Finder metadata from generated copies only, without following links.
xattr -rsd com.apple.FinderInfo "$APP" 2>/dev/null || true
xattr -rsd com.apple.ResourceFork "$APP" 2>/dev/null || true
IDENTITY="${DEVELOPER_ID:--}" 
if [[ "$BUNDLE_OCR" -eq 1 && ! -d "$APP/Contents/Resources/PageOCRRuntime/Resources/HandwrittenMath" ]]; then
  echo "Missing OCR runtime. Supply the Page OCR app path or use --lite." >&2
  exit 1
fi
# Some file providers refresh the bundle metadata as the frameworks are signed.
clean_bundle_metadata() {
  xattr -d com.apple.FinderInfo "$APP" 2>/dev/null || true
  xattr -d com.apple.ResourceFork "$APP" 2>/dev/null || true
}
if [[ "$IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP/Contents/Frameworks/FlutterMacOS.framework"
  codesign --force --sign - "$APP/Contents/Frameworks/App.framework"
  clean_bundle_metadata
  codesign --force --sign - "$APP"
else
  codesign --force --timestamp --options runtime --sign "$IDENTITY" "$APP/Contents/Frameworks/FlutterMacOS.framework"
  codesign --force --timestamp --options runtime --sign "$IDENTITY" "$APP/Contents/Frameworks/App.framework"
  clean_bundle_metadata
  codesign --force --timestamp --options runtime --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"
echo "Built macOS app: $APP"
