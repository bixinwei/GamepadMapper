#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]] || ! xcrun --sdk iphonesimulator --show-sdk-path >/dev/null 2>&1; then
    echo "SKIP: iOS simulator SDK unavailable"; exit 0
fi
UDID="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
for runtime, devices in reversed(list(d.items())):
    for dev in sorted(devices,key=lambda x:x.get("state")!="Booted"):
        if "iPhone" in dev["name"] and dev.get("isAvailable",True):
            print(dev["udid"]);sys.exit(0)
')"
if [[ -z "$UDID" ]]; then echo "SKIP: no installed iPhone simulator runtime"; exit 0; fi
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
<key>CFBundleShortVersionString</key><string>1.1</string>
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
then echo "SKIP: simulator could not boot within runner limit"; exit 0; fi
xcrun simctl uninstall "$UDID" org.gamepadmapper.runtime-test >/dev/null 2>&1 || true
xcrun simctl install "$UDID" "$APP"
CONTAINER="$(xcrun simctl get_app_container "$UDID" org.gamepadmapper.runtime-test data)"
xcrun simctl launch "$UDID" org.gamepadmapper.runtime-test
for i in {1..60}; do
    if [[ -s "$CONTAINER/Documents/gm-result.txt" ]]; then
        cat "$CONTAINER/Documents/gm-result.txt"; echo
        mkdir -p dist-ui
        cp "$CONTAINER/Documents/gm-result.txt" dist-ui/
        if [[ -d "$CONTAINER/Documents/gm-screenshots" ]]; then
            cp "$CONTAINER/Documents/gm-screenshots/"*.png dist-ui/
        fi
        grep -q '^PASS:' "$CONTAINER/Documents/gm-result.txt"; exit
    fi
    sleep 1
done
echo "ERROR: simulator runtime test did not produce result" >&2
exit 1
