#!/usr/bin/env bash
# Install the free build toolchain for Simba VR Activity.
# No root needed. Everything lands in $TOOLCHAIN_ROOT (default: $HOME/toolchain).
# On the cloud VM we use /tmp/toolchain so the workspace stays small.
set -euo pipefail

ROOT="${TOOLCHAIN_ROOT:-$HOME/toolchain}"
GODOT_VER="4.7.2"
GODOT_TAG="${GODOT_VER}-stable"
DL="$ROOT/downloads"

mkdir -p "$ROOT" "$DL"

say() { echo "[toolchain] $*"; }

# 1. Godot 4 headless editor binary
if [ ! -x "$ROOT/bin/godot" ]; then
  say "download Godot $GODOT_VER"
  curl -L -o "$DL/godot.zip" \
    "https://github.com/godotengine/godot/releases/download/${GODOT_TAG}/Godot_v${GODOT_TAG}_linux.x86_64.zip"
  unzip -o -q "$DL/godot.zip" -d "$ROOT/bin"
  mv "$ROOT/bin/Godot_v${GODOT_TAG}_linux.x86_64" "$ROOT/bin/godot"
  chmod +x "$ROOT/bin/godot"
fi

# 2. Android export templates (about 1 GB)
TPL_DIR="$HOME/.local/share/godot/export_templates/${GODOT_VER}.stable"
if [ ! -f "$TPL_DIR/android_debug.apk" ]; then
  say "download export templates"
  curl -L -o "$DL/templates.tpz" \
    "https://github.com/godotengine/godot/releases/download/${GODOT_TAG}/Godot_v${GODOT_TAG}_export_templates.tpz"
  rm -rf "$ROOT/templates_tmp"
  mkdir -p "$ROOT/templates_tmp"
  unzip -o -q "$DL/templates.tpz" -d "$ROOT/templates_tmp"
  mkdir -p "$TPL_DIR"
  cp -a "$ROOT/templates_tmp/templates/." "$TPL_DIR/"
fi

# 3. JDK 17 (Temurin, free)
if [ ! -x "$ROOT/jdk17/bin/java" ]; then
  say "download JDK 17"
  curl -L -o "$DL/jdk17.tar.gz" \
    "https://api.adoptium.net/v3/binary/latest/17/ga/linux/x64/jdk/hotspot/normal/eclipse"
  mkdir -p "$ROOT/jdk17"
  tar -xzf "$DL/jdk17.tar.gz" -C "$ROOT/jdk17" --strip-components=1
fi

# 4. Android command line tools + SDK packages
if [ ! -x "$ROOT/android-sdk/cmdline-tools/latest/bin/sdkmanager" ]; then
  say "download Android command line tools"
  curl -L -o "$DL/cmdline.zip" \
    "https://dl.google.com/android/repository/commandlinetools-linux-13114758_latest.zip"
  rm -rf "$ROOT/android-sdk"
  mkdir -p "$ROOT/android-sdk/cmdline-tools"
  unzip -o -q "$DL/cmdline.zip" -d "$ROOT/android-sdk/cmdline-tools"
  mv "$ROOT/android-sdk/cmdline-tools/cmdline-tools" "$ROOT/android-sdk/cmdline-tools/latest"
fi

export JAVA_HOME="$ROOT/jdk17"
export PATH="$JAVA_HOME/bin:$ROOT/android-sdk/platform-tools:$PATH"
SDKM="$ROOT/android-sdk/cmdline-tools/latest/bin/sdkmanager"

if [ ! -d "$ROOT/android-sdk/platforms/android-35" ]; then
  say "install Android SDK packages"
  # 'yes' ends with SIGPIPE when sdkmanager stops reading, so drop pipefail here.
  set +o pipefail
  yes | "$SDKM" --sdk_root="$ROOT/android-sdk" --licenses > /dev/null || true
  set -o pipefail
  "$SDKM" --sdk_root="$ROOT/android-sdk" \
    "platform-tools" "build-tools;35.0.0" "platforms;android-35"
fi

# 5. Debug signing key (APK must be signed to install)
if [ ! -f "$ROOT/debug.keystore" ]; then
  say "make debug keystore"
  "$JAVA_HOME/bin/keytool" -genkeypair -v \
    -keystore "$ROOT/debug.keystore" -storepass android -keypass android \
    -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US" > /dev/null
fi

# 6. Tell the Godot editor where the SDK, JDK and key are
SETTINGS="$HOME/.config/godot/editor_settings-4.7.tres"
mkdir -p "$(dirname "$SETTINGS")"
cat > "$SETTINGS" <<EOF
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$ROOT/android-sdk"
export/android/java_sdk_path = "$ROOT/jdk17"
export/android/debug_keystore = "$ROOT/debug.keystore"
export/android/debug_keystore_user = "androiddebugkey"
export/android/debug_keystore_pass = "android"
EOF

say "done: $ROOT"
say "godot: $ROOT/bin/godot"
