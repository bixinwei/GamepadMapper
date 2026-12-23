#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
BIN="$(mktemp -t gm-test.XXXXXX)"
trap 'rm -f "$BIN" "$BIN.profile" "$BIN.joystick"' EXIT
${CC:-cc} -std=c11 -Wall -Wextra -Werror src/GMCore.c tests/test_core.c -lm -o "$BIN"
"$BIN"
${CC:-cc} -std=c11 -O2 -Wall -Wextra -Werror src/GMCore.c tests/test_joystick.c -lm -o "$BIN.joystick"
"$BIN.joystick"
if [[ "$(uname -s)" == Darwin ]]; then
    xcrun clang -fobjc-arc -fblocks -O2 -Wall -Wextra src/GMCore.c src/GMProfile.m tests/test_profile.m -framework Foundation -o "$BIN.profile"
    "$BIN.profile"
    if [[ "${GM_RUN_SIMULATOR:-}" == 1 ]]; then bash tests/test_runtime.sh; fi
fi
