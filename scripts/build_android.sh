#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FLUTTER_BIN="${FLUTTER_BIN:-flutter}"

cd "$ROOT"
python3 scripts/android_ocr_assets.py
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"

test -f "${TARGET_NOTE_SIGNING:-../.target-note-signing-v2/signing.properties}" || { echo "Missing private v2 signing configuration." >&2; exit 1; }
EXTRA_DEFINES=()
if [[ -n "${TARGET_NOTE_RECOVERY_SHA256:-}" ]]; then
  [[ "$TARGET_NOTE_RECOVERY_SHA256" =~ ^[0-9a-f]{64}$ ]] || { echo "Invalid recovery APK digest." >&2; exit 1; }
  EXTRA_DEFINES+=("--dart-define=TARGET_NOTE_RECOVERY_SHA256=$TARGET_NOTE_RECOVERY_SHA256")
fi
"$FLUTTER_BIN" build apk --release --no-pub ${EXTRA_DEFINES[@]+"${EXTRA_DEFINES[@]}"} --dart-define="TARGET_NOTE_UPDATE_URL=${TARGET_NOTE_UPDATE_URL-https://raw.githubusercontent.com/targetmathematics01/target-note-2-downloads/main/update.json}"
OUT="$ROOT/dist/${TARGET_NOTE_RELEASE_DIR:-}"
mkdir -p "$OUT"
cp "$ROOT/build/app/outputs/flutter-apk/app-release.apk" "${OUT%/}/Target-Note-2-Android.apk"
echo "Built Android APK: ${OUT%/}/Target-Note-2-Android.apk"
