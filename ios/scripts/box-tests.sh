#!/bin/bash
# Runs focused Box verification with isolated DerivedData on the supplied simulator.
# Records the source HEAD and exact command beside each log and test result bundle.
# Usage: box-tests.sh <output-base> <simulator-id> <build|test|test-without-building> [test options]
set -euo pipefail
OUT=$1
SIM=$2
ACTION=$3
shift 3
cd "$(dirname "$0")/.."
# shellcheck source=ios/scripts/focused-tests.sh
source scripts/focused-tests.sh
if [[ $ACTION == test || $ACTION == test-without-building ]]; then
  require_test_selection "$@"
fi
COMMAND=(xcodebuild "$ACTION" -project HiBoss.xcodeproj -scheme HiBoss -configuration Debug
  -destination "platform=iOS Simulator,id=$SIM"
  -derivedDataPath /private/tmp/hiboss-box-provenance-dd CODE_SIGNING_ALLOWED=NO)
if [[ "$ACTION" == test || "$ACTION" == test-without-building ]]; then
  COMMAND+=(-parallel-testing-enabled NO -collect-test-diagnostics never -resultBundlePath "$OUT.xcresult")
fi
COMMAND+=("$@")
git rev-parse HEAD > "$OUT.head"
printf '%q ' "${COMMAND[@]}" > "$OUT.command"
printf '\n' >> "$OUT.command"
"${COMMAND[@]}" 2>&1 | tee "$OUT.log"
