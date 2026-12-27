#!/bin/bash
# Builds GYM, signs it with your Apple ID team and installs it on the connected iPhone.
#
#   Tools/install_on_iphone.sh            # the only available iPhone
#   Tools/install_on_iphone.sh <name>     # a specific one, required when several are available
#
# Requirements: the iPhone is connected (cable or the same Wi-Fi), unlocked, with Developer Mode on,
# and Xcode is signed in to your Apple ID (Xcode > Settings > Accounts).
#
# With a free Apple ID the app stops opening 7 days after the installation: run the script again, the data stays.
# Do not delete the app from the phone, its data would be deleted with it.
set -euo pipefail

cd "$(dirname "$0")/.."
BUNDLE_ID="com.derbikov.gym"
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
    print("\t".join([d.get("identifier", ""), hw.get("udid", ""), props.get("name", "iPhone")]))
PY
)"
rm -f "$DEVICES_JSON"
if [ -z "$DEVICE" ]; then
  echo "error: no connected iPhone found. Connect and unlock the phone, then run again." >&2
  exit 1
fi
if [ "$(printf '%s\n' "$DEVICE" | wc -l)" -gt 1 ]; then
  echo "error: several iPhones are available, say which one:" >&2
  printf '%s\n' "$DEVICE" | while IFS=$'\t' read -r _ _ name; do
    echo "  Tools/install_on_iphone.sh \"$name\"" >&2
  done
  exit 1
fi
IFS=$'\t' read -r DEVICE_ID DEVICE_UDID DEVICE_NAME <<<"$DEVICE"
echo "    $DEVICE_NAME"

echo "==> Building and signing"
LOG="$(mktemp -t gym-build).log"
# Built for this very phone: a generic build may be signed with a profile that was made for another one.
if ! xcodebuild -project GYM.xcodeproj -scheme GYM -configuration Debug \
    -destination "id=$DEVICE_UDID" -derivedDataPath "$DERIVED" \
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
EXPIRES="$(security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null || true)"
echo "Done. The app opens until ${EXPIRES:-about 7 days from now}: run this script again before that."
