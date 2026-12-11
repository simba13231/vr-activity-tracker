#!/usr/bin/env bash
# Add the Meta Quest VR launch markers to an exported APK and sign it again.
# Needs apktool.jar, zipalign and apksigner (Android build-tools).
# Usage: tools/questify.sh in.apk out.apk
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="${TOOLCHAIN_ROOT:-$HOME/toolchain}"
IN="$(realpath "$1")"
OUT="$(realpath -m "$2")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

APKTOOL="$ROOT/apktool.jar"
if [ ! -f "$APKTOOL" ]; then
  echo "[questify] download apktool"
  curl -L -o "$APKTOOL" \
    "https://github.com/iBotPeaches/Apktool/releases/download/v2.11.1/apktool_2.11.1.jar"
fi

BUILD_TOOLS="$ROOT/android-sdk/build-tools/35.0.0"
JAVA="$ROOT/jdk17/bin/java"
export JAVA_HOME="${JAVA_HOME:-$ROOT/jdk17}"
export PATH="$JAVA_HOME/bin:$PATH"

echo "[questify] decode"
"$JAVA" -jar "$APKTOOL" d -f -s "$IN" -o "$WORK/app" > /dev/null

# The Godot template ships one broken icon entry. aapt2 refuses to rebuild it.
python3 - "$WORK/app" <<'PY'
import pathlib, re, sys
path = pathlib.Path(sys.argv[1]) / "res/values-anydpi-v26/mipmaps.xml"
if path.exists():
    text = path.read_text()
    fixed = re.sub(r'(<item type="mipmap" name="themed_icon">)[^<]*(</item>)',
                   r'\1@mipmap/icon\2', text)
    if fixed != text:
        path.write_text(fixed)
        print("[questify] fixed the themed_icon resource")
PY

python3 tools/patch_quest_manifest.py "$WORK/app/AndroidManifest.xml"

echo "[questify] rebuild"
"$JAVA" -jar "$APKTOOL" b "$WORK/app" -o "$WORK/unsigned.apk" > /dev/null

echo "[questify] align and sign"
"$BUILD_TOOLS/zipalign" -f -p 4 "$WORK/unsigned.apk" "$WORK/aligned.apk"
"$BUILD_TOOLS/apksigner" sign \
  --ks "$ROOT/debug.keystore" --ks-pass pass:android --key-pass pass:android \
  --ks-key-alias androiddebugkey --v4-signing-enabled false \
  --out "$OUT" "$WORK/aligned.apk"
"$BUILD_TOOLS/apksigner" verify "$OUT"
echo "[questify] ok: $OUT"
