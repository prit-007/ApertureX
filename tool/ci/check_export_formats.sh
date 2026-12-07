#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../../app"
flutter test test/engine/export_format_validity_test.dart test/color/gpu_lut_equivalence_test.dart
