#!/bin/bash
# Release gate (T5): every unit test plus the UI tests listed in release-ui-tests.txt.
# Refuses to run when a UI test class has no line in that list, so a new class is not left out.
# Usage: release-tests.sh <output-base>. Records the revision, command, log and result bundle.
set -euo pipefail
OUT=$1
cd "$(dirname "$0")/.."
LIST=scripts/release-ui-tests.txt
classes=$(grep -rhoE '^\s*(final )?class [A-Za-z0-9]+UITests\b' UITests | awk '{print $NF}' | sort -u)
listed=$(grep -vE '^\s*(#|$)' "$LIST" | awk '{print ($1 == "skip") ? $2 : $1}' | cut -d/ -f1 | sort -u)
missing=$(comm -23 <(echo "$classes") <(echo "$listed"))
if [[ -n $missing ]]; then
  echo "release-ui-tests.txt has no line for: ${missing//$'\n'/ }" >&2
  exit 2
fi
source scripts/simulator.sh
simulator_acquire "iPhone 17"
args=(-only-testing:HiBossTests)
while read -r id; do
  args+=("-only-testing:HiBossUITests/$id")
done < <(grep -vE '^\s*(#|$|skip )' "$LIST" | awk '{print $1}')

run_release_tests() (
  set -e
  dd="$OUT-derived-data"
  build=(-project HiBoss.xcodeproj -scheme HiBoss -configuration Debug
    -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -derivedDataPath "$dd"
    CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES -parallel-testing-enabled NO)
  xcrun simctl bootstatus "$SIMULATOR_ID" -b
  xcodebuild build-for-testing "${build[@]}"
  xcrun simctl install "$SIMULATOR_ID" "$dd/Build/Products/Debug-iphonesimulator/HiBoss.app"
  xcrun simctl launch "$SIMULATOR_ID" ai.hiboss.app
  xcrun simctl terminate "$SIMULATOR_ID" ai.hiboss.app
  command=(xcodebuild test-without-building "${build[@]}" -collect-test-diagnostics never
    -resultBundlePath "$OUT.xcresult" "${args[@]}")
  printf '%q ' "${command[@]}" > "$OUT.command"
  "${command[@]}"
  xcrun xcresulttool get test-results tests --path "$OUT.xcresult" > "$OUT.tests.json"
  python3 scripts/release-test-coverage.py "$LIST" "$OUT.tests.json"
)
git rev-parse HEAD > "$OUT.head"
start=$(date +%s)
set +e
run_release_tests > "$OUT.log" 2>&1
status=$?
set -e
echo "release gate: $(( $(date +%s) - start )) s, exit $status" | tee "$OUT.elapsed"
exit "$status"
