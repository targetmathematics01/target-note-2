#!/usr/bin/env bash
# Repackage the previous tag under the same app ID and key. Reserve code 24
# for recovery. The next normal Android release must use at least 25.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
export TARGET_NOTE_SIGNING="${TARGET_NOTE_SIGNING:-$root/../.target-note-signing-v2/signing.properties}"
test -f "$TARGET_NOTE_SIGNING"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
git archive v2.1.11 | tar -x -C "$staging"
cd "$staging"
python3 - <<'PY'
from pathlib import Path
def change(file, old, new):
    p=Path(file)
    data=p.read_text()
    assert data.count(old)==1, file
    p.write_text(data.replace(old,new))
change('pubspec.yaml','2.1.11+16','2.1.11-recovery+24')
change('lib/data/services/update_service.dart','build = 16;', 'build = 24;')
# Old sync code cannot interpret new recovery flags. Leave the link on disk
# for the next regular release but never start it automatically here.
change('lib/ui/features/notebook/view_models/notebook_view_model.dart',
       'if (!_closed) await autoSync.initialize();',
       "_statusMessage = 'Recovery mode. Auto Sync is paused. Keep working locally.';")
PY
flutter --no-version-check pub get --offline
bash scripts/build_android.sh
dir="$root/dist/${TARGET_NOTE_RELEASE_DIR:-2.1.15-local}"
mkdir -p "$dir"
cp "dist/${TARGET_NOTE_RELEASE_DIR:-}/Target-Note-2-Android.apk" "$dir/Target-Note-2.1.11-recovery-24.apk"
