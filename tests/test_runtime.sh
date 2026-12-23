#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
MODE="${GM_NATIVE_TOUCH:-0}"
OUT=dist-ui; RESULT=gm-result.txt
if [[ "$MODE" == 1 ]]; then OUT=dist-native; RESULT=gm-native-result.txt; fi
mkdir -p "$OUT"
unavailable() {
    printf 'FAIL: %s\n' "$1" | tee "$OUT/$RESULT"
    if [[ "${CI:-}" == true ]]; then exit 1; fi
    exit 2
}
if [[ "$(uname -s)" != Darwin ]] || ! xcrun --sdk iphonesimulator --show-sdk-path >/dev/null 2>&1; then
    unavailable "iOS simulator SDK unavailable"
fi
UDID="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
for runtime, devices in reversed(list(d.items())):
    for dev in sorted(devices,key=lambda x:x.get("state")!="Booted"):
        if "iPhone" in dev["name"] and dev.get("isAvailable",True):
            print(dev["udid"]);sys.exit(0)
')"
if [[ -z "$UDID" ]]; then unavailable "no installed iPhone simulator runtime"; fi
TMP="$(mktemp -d -t gm-runtime.XXXXXX)"
cleanup(){ rm -rf "$TMP"; }
trap cleanup EXIT
APP="$TMP/GMRuntime.app"; mkdir -p "$APP"
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
xcrun --sdk iphonesimulator clang -target "$(uname -m)-apple-ios15.0-simulator" -isysroot "$SDK" \
    -fobjc-arc -fblocks -O2 -Wno-deprecated-declarations -Wno-unused-parameter \
    tests/test_runtime.m src/GMProfile.m src/GMCore.c src/GMTouchEngine.m src/GMTouchRepair.m \
    -framework UIKit -framework Foundation -framework CoreFoundation -framework QuartzCore -framework GameController -framework CoreGraphics \
    -o "$APP/GMRuntime"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.gamepadmapper.runtime-test</string>
<key>CFBundleName</key><string>GMRuntime</string>
<key>CFBundleDisplayName</key><string>GMRuntime</string>
<key>CFBundleExecutable</key><string>GMRuntime</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.5</string>
<key>MinimumOSVersion</key><string>15.0</string>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>LSRequiresIPhoneOS</key><true/>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
if ! python3 - "$UDID" <<'PYBOOT'
import subprocess,sys
try:
    sys.exit(subprocess.run(["xcrun","simctl","bootstatus",sys.argv[1],"-b"],timeout=180).returncode)
except subprocess.TimeoutExpired:
    print("Simulator boot timeout (180 seconds)",flush=True)
    sys.exit(124)
PYBOOT
then unavailable "simulator could not boot within runner limit"; fi
xcrun simctl uninstall "$UDID" org.gamepadmapper.runtime-test >/dev/null 2>&1 || true
xcrun simctl install "$UDID" "$APP"
CONTAINER="$(xcrun simctl get_app_container "$UDID" org.gamepadmapper.runtime-test data)"
if [[ "$MODE" == 1 ]]; then
    xcrun simctl launch "$UDID" org.gamepadmapper.runtime-test --native-touch
else
    xcrun simctl launch "$UDID" org.gamepadmapper.runtime-test
fi
for i in {1..120}; do
    if [[ -s "$CONTAINER/Documents/$RESULT" ]]; then
        cat "$CONTAINER/Documents/$RESULT"; echo
        cp "$CONTAINER/Documents/$RESULT" "$OUT/"
        if [[ "$MODE" != 1 && -d "$CONTAINER/Documents/gm-screenshots" ]]; then
            cp "$CONTAINER/Documents/gm-screenshots/"*.png "$OUT/"
        fi
        grep -q '^PASS:' "$CONTAINER/Documents/$RESULT"; exit
    fi
    sleep 1
done
unavailable "simulator runtime test did not produce $RESULT within 120 seconds (possible launch failure/crash)"
