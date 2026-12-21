#!/usr/bin/env bash
# Host tests: no device, SDK or NDK needed.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
CPP_DIR="$ROOT_DIR/module/zygisk/main/cpp"
CXX="${CXX:-c++}"

"$CXX" -std=c++20 -g -O1 -Wall -Wextra -Werror \
  -fsanitize=address,undefined -fno-sanitize-recover=all \
  -I"$CPP_DIR" "$ROOT_DIR/tests/unit/parcel_codec_test.cpp" "$CPP_DIR/parcel_codec.cpp" \
  -o "$WORK_DIR/parcel_codec_test"
"$WORK_DIR/parcel_codec_test"
