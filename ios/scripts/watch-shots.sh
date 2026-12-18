#!/bin/bash
# Captures the Watch app's demo screens on a Watch simulator.
# Usage: scripts/watch-shots.sh <out-dir> [device-name]   (run from ios/)
# Each state is a fresh launch with HIBOSS_WATCH_DEMO=1 plus the state's variables.
# LANGUAGE=zh-Hans captures the app in that language.
set -euo pipefail
out=${1:?out dir}
device=${2:-"Apple Watch Series 12 (46mm)"}
mkdir -p "$out"
xcodegen -q
udid=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
name=sys.argv[1]
for runtime, devices in json.load(sys.stdin)['devices'].items():
    for d in devices:
        if d['name'] == name and 'watchOS' in runtime: print(d['udid']); sys.exit()
sys.exit('no simulator named ' + name)" "$device")
xcodebuild build -project HiBoss.xcodeproj -scheme HiBossWatch -destination "id=$udid" \
  -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO > "$out/build.log" 2>&1 || { tail -20 "$out/build.log"; exit 1; }
app=$(find "$out/dd/Build/Products" -name HiBossWatch.app -path '*watchsimulator*' | head -1)
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" > /dev/null
xcrun simctl install "$udid" "$app"
bundle=ai.hiboss.app.watchkitapp
shot() { # name, then KEY=VALUE pairs
  local name=$1; shift
  xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
  env "${@/#/SIMCTL_CHILD_}" SIMCTL_CHILD_HIBOSS_WATCH_DEMO=1 xcrun simctl launch "$udid" "$bundle" \
    ${LANGUAGE:+-AppleLanguages "($LANGUAGE)"} > /dev/null
  sleep "${WAIT:-3}"
  xcrun simctl io "$udid" screenshot "$out/$name.png" > /dev/null 2>&1
  echo "$out/$name.png"
}
shot queue
shot detail HIBOSS_WATCH_DEMO_OPEN=demo-deploy
shot text-ask HIBOSS_WATCH_DEMO_OPEN=demo-docs
shot options HIBOSS_WATCH_DEMO_OPEN=demo-deploy HIBOSS_WATCH_DEMO_SCROLL=options
shot confirm HIBOSS_WATCH_DEMO_OPEN=demo-deploy HIBOSS_WATCH_DEMO_CONFIRM=Hold
WAIT=1 shot sending HIBOSS_WATCH_DEMO_OPEN=demo-deploy HIBOSS_WATCH_DEMO_ANSWER=Hold HIBOSS_WATCH_DEMO_SCROLL=options
WAIT=4 shot sent HIBOSS_WATCH_DEMO_OPEN=demo-deploy HIBOSS_WATCH_DEMO_ANSWER=Hold
shot unreachable HIBOSS_WATCH_DEMO_OPEN=demo-deploy HIBOSS_WATCH_DEMO_UNREACHABLE=1 HIBOSS_WATCH_DEMO_SCROLL=options
shot failed HIBOSS_WATCH_DEMO_OPEN=demo-deploy HIBOSS_WATCH_DEMO_UNREACHABLE=1 HIBOSS_WATCH_DEMO_ANSWER=Hold
shot message HIBOSS_WATCH_DEMO_MESSAGE=demo-note
xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
rm -rf "$out/dd"
