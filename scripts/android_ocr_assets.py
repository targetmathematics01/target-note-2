"""Fetch pinned, redistributable Tesseract runtime and offline models."""
from pathlib import Path
from hashlib import sha256
import subprocess
root = Path(__file__).resolve().parents[1] / "android/app"
data = "https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/main/"
aar = "https://jitpack.io/com/github/adaptech-cz/Tesseract4Android/tesseract4android/4.8.0/tesseract4android-4.8.0.aar"
for location, url, digest in [
    ("libs/tesseract4android-4.8.0.aar", aar, "5bcff63c12baf46bfad9776292c93df62421cec3fe52eb62f03202f49bda8c34"),
    ("src/main/assets/tessdata/eng.traineddata",data+"eng.traineddata","7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2"),
    ("src/main/assets/tessdata/mya.traineddata",data+"mya.traineddata","02aa6c25cfe9e583fa7b5d4131eac948f962308983f0f397df077dea58212b03"),
]:
    target = root / location
    if target.is_file() and sha256(target.read_bytes()).hexdigest() == digest:
        continue
    target.parent.mkdir(parents=True, exist_ok=True)
    payload = subprocess.check_output(["curl", "--proto", "=https", "-fsSL", "--retry", "3", "--max-time", "180", url])
    if sha256(payload).hexdigest() != digest:
        raise SystemExit(f"Invalid digest for {location}")
    target.write_bytes(payload)
