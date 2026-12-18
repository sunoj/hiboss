#!/bin/bash
# Fails when a Watch app closure that WatchConnectivity or the notification center calls on its own
# queue carries Swift's main-actor check, which stops the app on the first reply from the iPhone
# or the first notification tap. Simulators never
# deliver that reply (the pair does not see the Watch app as installed), so no run catches it.
# Usage: scripts/watch-handler-isolation.sh [out-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-$(mktemp -d)}; mkdir -p "$out"
xcodegen -q
xcodebuild build -project HiBoss.xcodeproj -scheme HiBossWatch -destination 'generic/platform=watchOS Simulator' \
  -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO > "$out/build.log" 2>&1 || { tail -20 "$out/build.log"; exit 1; }
dylib=$(find "$out/dd/Build/Products" -name HiBossWatch.debug.dylib | head -1)
checked=$(xcrun otool -arch arm64 -tV "$dylib" | awk '/^_\$s.*:$/ {fn = $0} /swift_task_isCurrentExecutor/ {print fn}' \
  | sort -u | xcrun swift-demangle)
handlers=$(grep -E 'in HiBossWatch\.WatchStore\.\(send in|WatchStore\.session\(|WatchAppDelegate\.userNotificationCenter\(' \
  <<< "$checked" || true)
if [ -n "$handlers" ]; then
  echo "Watch handlers isolated to the main actor (they trap off the main queue):"
  echo "$handlers"
  exit 1
fi
echo "WatchConnectivity and notification handlers carry no main-actor check"
