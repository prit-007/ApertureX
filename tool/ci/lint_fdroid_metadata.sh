#!/usr/bin/env bash
# Lint the F-Droid metadata with the real fdroidserver.
#
# `fdroid server lint` was removed in fdroidserver 2.x; the replacement is
# `fdroid lint <appid>`, which needs a repository layout:
#
#   <repo>/config/                                 (categories, antiFeatures)
#   <repo>/metadata/<appid>.yml                    (our metadata)
#   <repo>/metadata/<appid>/en-US/                 (the fastlane listing)
#
# The config directory is the one fdroiddata uses — without it every
# category is reported as invalid, which is a false positive.
#
# Usage:
#   tool/ci/lint_fdroid_metadata.sh [path-to-fdroiddata-checkout]
#
# The fdroiddata checkout is optional: without it the script still checks the
# formatting invariants that do not need the category list.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
APPID="com.devparadise.aperturex"
FDROIDDATA="${1:-$ROOT/../fdroiddata}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/metadata/$APPID"
cp "$ROOT/docs/fdroid-metadata.yml" "$WORK/metadata/$APPID.yml"
cp -r "$ROOT/fastlane/metadata/android/en-US" "$WORK/metadata/$APPID/en-US"

if [ -d "$FDROIDDATA/config" ]; then
  cp -r "$FDROIDDATA/config" "$WORK/config"
  echo "Using categories from $FDROIDDATA/config"
else
  echo "No fdroiddata checkout at $FDROIDDATA — category checks are skipped."
fi

cd "$WORK"

if ! command -v fdroid >/dev/null 2>&1; then
  echo "fdroid not found on PATH (pip install fdroidserver)." >&2
  exit 1
fi

echo "Running: fdroid lint --force-yamllint $APPID"
fdroid lint --force-yamllint "$APPID"
echo "F-Droid metadata lint clean."
