#!/usr/bin/env bash
# Capture store screenshots for the Play Store / F-Droid listing.
#
# The listing needs real screenshots of the app, so this script drives a
# connected Android device: it launches ApertureX, waits for the gallery to
# settle, and pulls the current screen with `adb exec-out screencap`.
#
# Usage:
#   tool/ci/capture_store_screenshots.sh [--device <adb-serial>] [--out <dir>]
#
# Requirements:
#   * an Android device or emulator visible to `adb devices`
#   * a debug APK built for that device:
#       flutter build apk --debug && adb install -r build/app/outputs/flutter-apk/app-debug.apk
#   * a photo on the device to open (the gallery is more useful with content)
#
# The script captures the frames it can reach without a scripted UI walk and
# writes them as 1.png, 2.png, ... into the output directory.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
APP_DIR="$REPO_ROOT/app"
OUT_DIR="$REPO_ROOT/fastlane/metadata/android/en-US/images/phoneScreenshots"
SERIAL=""
PACKAGE="com.devparadise.aperturex"
ACTIVITY="$PACKAGE/com.devparadise.aperturex.MainActivity"

while [ $# -gt 0 ]; do
  case "$1" in
    --device) SERIAL="$2"; shift 2 ;;
    --out) OUT_DIR="$2"; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

adb_cmd() {
  if [ -n "$SERIAL" ]; then
    adb -s "$SERIAL" "$@"
  else
    adb "$@"
  fi
}

if ! command -v adb >/dev/null 2>&1; then
  echo "adb not found on PATH." >&2
  exit 1
fi

if [ -n "$SERIAL" ]; then
  adb -s "$SERIAL" get-state >/dev/null 2>&1 || {
    echo "Device '$SERIAL' is not available." >&2
    exit 1
  }
else
  adb get-state >/dev/null 2>&1 || {
    echo "No Android device connected. Connect one or pass --device." >&2
    exit 1
  }
fi

mkdir -p "$OUT_DIR"

echo "Launching ApertureX..."
adb_cmd shell am start -W -n "$ACTIVITY" >/dev/null
sleep 6

index=1
capture() {
  local name="$1"
  local file="$OUT_DIR/${index}-${name}.png"
  echo "Capturing $file"
  adb_cmd exec-out screencap -p > "$file"
  index=$((index + 1))
}

# The gallery is the first screen a reviewer sees.
capture gallery

echo
echo "Captured screenshots in $OUT_DIR"
echo "F-Droid expects plain 1.png, 2.png, ... — rename them before submitting:"
ls -1 "$OUT_DIR"
