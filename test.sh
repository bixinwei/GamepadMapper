#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
BIN="$(mktemp -t gm-test.XXXXXX)"
trap 'rm -f "$BIN"' EXIT
${CC:-cc} -std=c11 -Wall -Wextra -Werror src/GMCore.c tests/test_core.c -lm -o "$BIN"
"$BIN"
