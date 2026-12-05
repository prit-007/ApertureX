#!/usr/bin/env bash
# Install the pinned Rust toolchain and the Android targets.
#
# The release APKs must be reproducible, so the engine is built with an exact
# rustc version instead of the drifting `stable` channel. The version lives in
# tool/ci/rust-toolchain-version and is read from there by every caller:
#
#   * GitHub CI (.github/workflows/ci.yml)
#   * the F-Droid recipe (docs/fdroid-metadata.yml)
#
# Cargokit (app/rust_builder/cargokit) reads CARGOKIT_TOOLCHAIN and runs
# `rustup run <version> cargo build`, so the toolchain the APK is built with is
# the one pinned here.
#
# Usage:
#   tool/ci/fdroid_rust_setup.sh
#
# It is idempotent: an already-installed toolchain short-circuits, so a second
# run needs no network.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
VERSION="$(tr -d '[:space:]' < "$ROOT/tool/ci/rust-toolchain-version")"

TARGETS=(
  aarch64-linux-android
  armv7-linux-androideabi
  x86_64-linux-android
  i686-linux-android
)

if ! command -v rustup >/dev/null 2>&1; then
  echo "rustup not found on PATH." >&2
  exit 1
fi

echo "Installing Rust $VERSION with: ${TARGETS[*]}"
rustup toolchain install "$VERSION" --profile minimal --no-self-update
for target in "${TARGETS[@]}"; do
  rustup target add --toolchain "$VERSION" "$target"
done

echo "Rust $VERSION ready."
echo "Export CARGOKIT_TOOLCHAIN=$VERSION before building the engine."
