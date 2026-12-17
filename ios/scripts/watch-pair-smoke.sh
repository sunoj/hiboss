#!/bin/bash
# Exercises the real WatchConnectivity path between paired simulators, without demo data:
# the Watch app asks the iPhone app for its decisions and screenshots what it shows.
# Usage: scripts/watch-pair-smoke.sh <out-dir>   (run from ios/)
# With no account on the iPhone simulator, the expected Watch screen is "Not signed in".
set -euo pipefail
out=${1:?out dir}
mkdir -p "$out"
xcodegen -q
phone_name="HiBoss Watch Pair iPhone"
watch_name="HiBoss Watch Pair Watch"
find_device() { xcrun simctl list devices available -j | python3 -c "
import json,sys
for runtime, devices in json.load(sys.stdin)['devices'].items():
    for d in devices:
        if d['name'] == sys.argv[1]: print(d['udid']); sys.exit()" "$1"; }
phone=$(find_device "$phone_name")
[ -n "$phone" ] || phone=$(xcrun simctl create "$phone_name" "iPhone 18 Pro")
watch=$(find_device "$watch_name")
[ -n "$watch" ] || watch=$(xcrun simctl create "$watch_name" "Apple Watch Series 12 (46mm)")
xcrun simctl list pairs | grep -q "$watch" || xcrun simctl pair "$watch" "$phone" > /dev/null
xcodebuild build -project HiBoss.xcodeproj -scheme HiBoss -destination "id=$phone" \
  -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO > "$out/build.log" 2>&1 || { tail -20 "$out/build.log"; exit 1; }
products="$out/dd/Build/Products"
for device in "$phone" "$watch"; do
  xcrun simctl boot "$device" 2>/dev/null || true
  xcrun simctl bootstatus "$device" > /dev/null
done
xcrun simctl install "$phone" "$products/Debug-iphonesimulator/HiBoss.app"
xcrun simctl install "$watch" "$products/Debug-watchsimulator/HiBossWatch.app"
xcrun simctl terminate "$watch" ai.hiboss.app.watchkitapp 2>/dev/null || true
xcrun simctl launch "$phone" ai.hiboss.app > /dev/null
sleep 5
xcrun simctl launch "$watch" ai.hiboss.app.watchkitapp > /dev/null
sleep "${WAIT:-12}"
xcrun simctl io "$watch" screenshot "$out/watch.png" > /dev/null 2>&1
xcrun simctl io "$phone" screenshot "$out/phone.png" > /dev/null 2>&1
xcrun simctl spawn "$phone" log show --last 2m --style compact \
  --predicate 'subsystem == "ai.hiboss.app" AND category == "Watch"' > "$out/phone-watch.log" 2>&1 || true
rm -rf "$out/dd"
echo "$out/watch.png"
