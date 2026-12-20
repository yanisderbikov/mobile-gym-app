#!/bin/bash
# Builds GYM, signs it with your Apple ID team and installs it on the connected iPhone.
#
#   Tools/install_on_iphone.sh            # first connected iPhone
#   Tools/install_on_iphone.sh <name>     # a specific device, e.g. "iHui iPhone (2)"
#
# Requirements: the iPhone is connected (cable or the same Wi-Fi), unlocked, with Developer Mode on,
# and Xcode is signed in to your Apple ID (Xcode > Settings > Accounts).
set -euo pipefail

cd "$(dirname "$0")/.."
BUNDLE_ID="com.yanisderbikov.GYM"
DERIVED="build/DeviceDD"
APP="$DERIVED/Build/Products/Debug-iphoneos/GYM.app"
WANTED="${1:-}"

echo "==> Looking for a connected iPhone"
DEVICES_JSON="$(mktemp -t gym-devices).json"
xcrun devicectl list devices --json-output "$DEVICES_JSON" >/dev/null 2>&1 || true
DEVICE="$(/usr/bin/python3 - "$DEVICES_JSON" "$WANTED" <<'PY'
import json, sys
path, wanted = sys.argv[1], sys.argv[2]
try:
    devices = json.load(open(path))["result"]["devices"]
except Exception:
    devices = []
for d in devices:
    hw = d.get("hardwareProperties", {})
    props = d.get("deviceProperties", {})
    conn = d.get("connectionProperties", {})
    if hw.get("deviceType") != "iPhone":
        continue
    if wanted and wanted not in (props.get("name"), d.get("identifier"), hw.get("udid")):
        continue
    if conn.get("tunnelState") == "unavailable":
        continue
    print(d.get("identifier", "") + "\t" + props.get("name", "iPhone"))
    break
PY
)"
rm -f "$DEVICES_JSON"
if [ -z "$DEVICE" ]; then
  echo "error: no connected iPhone found. Connect and unlock the phone, then run again." >&2
  exit 1
fi
DEVICE_ID="${DEVICE%%$'\t'*}"
DEVICE_NAME="${DEVICE#*$'\t'}"
echo "    $DEVICE_NAME"

echo "==> Building and signing"
LOG="$(mktemp -t gym-build).log"
if ! xcodebuild -project GYM.xcodeproj -scheme GYM -configuration Debug \
    -destination 'generic/platform=iOS' -derivedDataPath "$DERIVED" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration build >"$LOG" 2>&1; then
  grep -E "error:|BUILD FAILED" "$LOG" | head -20 >&2 || true
  if grep -q "No Accounts" "$LOG"; then
    echo >&2
    echo "Xcode is not signed in to an Apple ID." >&2
    echo "Open Xcode > Settings > Accounts, add your Apple ID, then run this script again." >&2
  fi
  echo "Full log: $LOG" >&2
  exit 1
fi
rm -f "$LOG"

echo "==> Installing on $DEVICE_NAME"
xcrun devicectl device install app --device "$DEVICE_ID" "$APP"

echo "==> Launching"
if ! xcrun devicectl device process launch --device "$DEVICE_ID" "$BUNDLE_ID"; then
  echo "Installed. If iOS refuses to open the app, trust the developer on the phone:" >&2
  echo "Settings > General > VPN & Device Management > your Apple ID > Trust." >&2
fi
echo "Done."
