#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
c++ -std=c++17 -Wall -Wextra -Werror tests/test_core.cpp -o /tmp/h5lc-core-test
/tmp/h5lc-core-test
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANG="$(xcrun --sdk iphoneos --find clang++)"
mkdir -p dist
"$CLANG" -target arm64-apple-ios15.0 -isysroot "$SDK" -fobjc-arc -fblocks -fvisibility=hidden -std=c++17 -O2 -gline-tables-only -dynamiclib \
 -Wl,-install_name,@rpath/H5GG-LiveContainer.dylib -Wl,-current_version,0.3 -Wl,-compatibility_version,0.1 \
 -Wno-deprecated-declarations -framework UIKit -framework Foundation -framework JavaScriptCore -framework QuartzCore -framework CoreGraphics \
 src/H5LC.mm -o dist/H5GG-LiveContainer.dylib
codesign --force --sign - dist/H5GG-LiveContainer.dylib
cp LICENSE.upstream dist/
file dist/H5GG-LiveContainer.dylib
xcrun lipo -info dist/H5GG-LiveContainer.dylib
shasum -a 256 dist/H5GG-LiveContainer.dylib > dist/SHA256.txt
