#!/usr/bin/env bash
# Build the APK. Needs tools/install-toolchain.sh to have run first.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="${TOOLCHAIN_ROOT:-$HOME/toolchain}"
GODOT="$ROOT/bin/godot"
export HOME="${HOME:-$ROOT/home}"
export JAVA_HOME="$ROOT/jdk17"
export PATH="$JAVA_HOME/bin:$ROOT/android-sdk/platform-tools:$PATH"

mkdir -p build dist

echo "[build] import resources"
"$GODOT" --headless --path . --import

echo "[build] maths tests"
"$GODOT" --headless --path . --script res://tests/test_metrics.gd

echo "[build] export APK"
"$GODOT" --headless --path . --export-debug "Meta Quest" build/SimbaVRActivity-unsigned.apk

echo "[build] add Quest VR markers and sign"
bash tools/questify.sh build/SimbaVRActivity-unsigned.apk dist/SimbaVRActivity.apk

ls -lh dist/SimbaVRActivity.apk
echo "[build] ok"
