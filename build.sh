#!/usr/bin/env bash
# Build a normal, on-device arm64 Mach-O dylib; intended for Xcode's iPhoneOS SDK.
set -euo pipefail
cd "$(dirname "$0")"
if ! command -v xcrun >/dev/null 2>&1; then
  echo 'ERROR: xcrun/iPhoneOS SDK not present. Build on macOS with Xcode.' >&2; exit 2
fi
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANG="$(xcrun --sdk iphoneos --find clang)"
mkdir -p dist
"$CLANG" -target arm64-apple-ios15.0 -isysroot "$SDK" -fobjc-arc -fblocks -O2 -gline-tables-only \
  -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations \
  -dynamiclib -Wl,-install_name,@rpath/GamepadMapper.dylib \
  -Wl,-compatibility_version,1.0 -Wl,-current_version,1.5 \
  src/GamepadMapper.m src/GMProfile.m src/GMTouchEngine.m src/GMTouchRepair.m src/GMCore.c \
  -framework UIKit -framework Foundation -framework CoreFoundation -framework QuartzCore \
  -framework CoreGraphics -framework GameController -o dist/GamepadMapper.dylib
if command -v codesign >/dev/null; then codesign --force --sign - dist/GamepadMapper.dylib; fi
file dist/GamepadMapper.dylib | tee dist/build-info.txt
xcrun lipo -info dist/GamepadMapper.dylib | tee -a dist/build-info.txt
xcrun otool -hv dist/GamepadMapper.dylib | tee -a dist/build-info.txt
xcrun otool -L dist/GamepadMapper.dylib | tee -a dist/build-info.txt
xcrun otool -l dist/GamepadMapper.dylib > dist/load-commands.txt
shasum -a 256 dist/GamepadMapper.dylib | tee dist/SHA256.txt
