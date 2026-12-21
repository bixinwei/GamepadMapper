#!/usr/bin/env bash
set -euo pipefail
ROOT="$(pwd)"
SRC="$ROOT/upstream"
OUT="$ROOT/h5gg-original-dist"
mkdir -p "$OUT"
cp "$ROOT/h5gg-original/LCSelfTest.h" "$ROOT/h5gg-original/LCFreeze.h" "$ROOT/h5gg-original/LCEndian.h" "$SRC/"
cp "$ROOT/h5gg-original/test_original.mm" "$SRC/"
cd "$SRC"

# Compare the actual original engine and patched engine on live Mach VM pages,
# not a mock. Preserve the original header solely for the baseline test.
cp MemScan.h MemScan.unpatched.h
python3 - <<'PY'
from pathlib import Path
p=Path('MemScan.h'); s=p.read_text().replace('#include <ext/hash_map>','#include <map>\n#include <algorithm>');p.write_text(s)
PY
set +e
xcrun --sdk macosx clang++ -std=gnu++14 -fobjc-arc -fblocks -Wno-format -Wno-deprecated-register -Wno-deprecated-declarations -framework Foundation test_original.mm -o "$OUT/baseline-test" > "$OUT/baseline-build.log" 2>&1
baseline_compile=$?
if [ "$baseline_compile" == 0 ]; then
  "$OUT/baseline-test" > "$OUT/baseline-test.log" 2>&1
  baseline_run=$?
  echo "Baseline original native Mach test exit: $baseline_run"
  tail -n 8 "$OUT/baseline-test.log"
else
  echo "Baseline original native Mach build exit: $baseline_compile"
  tail -n 20 "$OUT/baseline-build.log"
fi
set -e
mv MemScan.unpatched.h MemScan.h
python3 "$ROOT/h5gg-original/patch.py" "$SRC"
python3 "$ROOT/h5gg-original/patch81.py" "$SRC"
python3 "$ROOT/h5gg-original/patch82.py" "$SRC"
python3 "$ROOT/h5gg-original/patch84.py" "$SRC"
python3 "$ROOT/h5gg-original/patch85.py" "$SRC"
python3 "$ROOT/h5gg-original/patch86.py" "$SRC"
python3 "$ROOT/h5gg-original/patch87.py" "$SRC"
xcrun --sdk macosx clang++ -std=c++14 -O2 "$ROOT/h5gg-original/test_endian.cpp" -o "$OUT/endian-test"
"$OUT/endian-test" | tee "$OUT/endian-test.log"
rm "$OUT/endian-test"
node "$ROOT/h5gg-original/test_cursor.js" Index.html Index-en.html | tee "$OUT/caret-test.log"
node "$ROOT/h5gg-original/test_lock_ui.js" Index.html Index-en.html | tee "$OUT/lock-ui-test.log"
node "$ROOT/h5gg-original/test_endian_ui.js" Index.html Index-en.html | tee "$OUT/endian-ui-test.log"
xcrun --sdk macosx clang++ -std=gnu++14 -fobjc-arc -fblocks -Wno-format -Wno-deprecated-register -Wno-deprecated-declarations -framework Foundation test_original.mm -o "$OUT/native-test"
"$OUT/native-test" 2>&1 | tee "$OUT/native-test.log"
grep -Fq 'PASS: explicit per-address lock' "$OUT/native-test.log"
grep -Fq 'PASS: asynchronous lock timer' "$OUT/native-test.log"
grep -Fq 'PASS: background lock lifecycle' "$OUT/native-test.log"
grep -Fq 'PASS: shared mapped guest RAM BE search' "$OUT/native-test.log"
grep -Fq 'PASS: original JJMemoryEngine;' "$OUT/native-test.log"
rm -f "$OUT/native-test" "$OUT/baseline-test"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANG="$(xcrun --sdk iphoneos --find clang)"
CLANGXX="$(xcrun --sdk iphoneos --find clang++)"
FLAGS=(-target arm64-apple-ios15.0 -isysroot "$SDK" -O2 -fvisibility=hidden -Wno-deprecated-declarations -Wno-format)
"$CLANGXX" "${FLAGS[@]}" -std=gnu++14 -fobjc-arc -fblocks -Wno-deprecated-register -c Tweak.mm -o "$OUT/Tweak.o"
"$CLANGXX" "${FLAGS[@]}" -std=gnu++14 -c ldid-master/ldid.cpp -o "$OUT/ldid.o"
"$CLANG" "${FLAGS[@]}" -c ldid-master/lookup2.c -o "$OUT/lookup2.o"
"$CLANGXX" "${FLAGS[@]}" -dynamiclib -Wl,-install_name,@rpath/H5GG.dylib -Wl,-current_version,8.7 -Wl,-compatibility_version,7.9 \
 "$OUT/Tweak.o" "$OUT/ldid.o" "$OUT/lookup2.o" \
 -framework UIKit -framework Foundation -framework CoreFoundation -framework CoreGraphics -framework QuartzCore -framework JavaScriptCore -framework SystemConfiguration -framework Security -framework WebKit \
 -o "$OUT/H5GG.dylib"
rm -f "$OUT/"*.o
codesign --force --sign - "$OUT/H5GG.dylib"
codesign --verify "$OUT/H5GG.dylib"
file "$OUT/H5GG.dylib"
xcrun lipo -info "$OUT/H5GG.dylib"
shasum -a 256 "$OUT/H5GG.dylib" > "$OUT/SHA256.txt"
cp LICENSE "$OUT/LICENSE-H5GG"
cp ldid-master/COPYING "$OUT/LICENSE-ldid"
