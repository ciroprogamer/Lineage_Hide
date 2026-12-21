#!/usr/bin/env bash
# Host tests: no device, SDK or NDK needed.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
CPP_DIR="$ROOT_DIR/module/zygisk/main/cpp"
CXX="${CXX:-c++}"

build() {
  "$CXX" -std=c++20 -g -O1 -Wall -Wextra -Werror \
    -fsanitize=address,undefined -fno-sanitize-recover=all \
    -I"$CPP_DIR" "$ROOT_DIR/tests/unit/$1_test.cpp" "$CPP_DIR/$1.cpp" -o "$WORK_DIR/$1_test"
}

build parcel_codec &
codec_pid=$!
build fd_alias
wait "$codec_pid"
"$WORK_DIR/parcel_codec_test"
mkdir "$WORK_DIR/fd_alias"
"$WORK_DIR/fd_alias_test" "$WORK_DIR/fd_alias"
