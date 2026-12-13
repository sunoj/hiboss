#!/bin/bash
# Simulator ownership helpers for local iOS verification scripts.
# Uses simbox when available; otherwise boots and releases an idle simulator.

simulator_cleanup() {
  if [[ -n ${SIMULATOR_LEASE:-} ]]; then
    simbox release "$SIMULATOR_LEASE"
  elif [[ ${SIMULATOR_BOOTED:-0} == 1 ]]; then
    xcrun simctl shutdown "$SIMULATOR_ID"
  fi
}

simulator_acquire() {
  local device_type=$1 lease
  SIMULATOR_LEASE=
  SIMULATOR_BOOTED=0
  trap simulator_cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  if command -v simbox >/dev/null 2>&1; then
    lease=$(simbox lease --type "$device_type")
    read -r SIMULATOR_LEASE SIMULATOR_ID <<< "$lease"
  else
    SIMULATOR_ID=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
name = sys.argv[1]
for devices in json.load(sys.stdin)["devices"].values():
    for device in devices:
        if device["name"] == name and device.get("state") == "Shutdown":
            print(device["udid"])
            sys.exit(0)
sys.exit("No shutdown simulator available for: " + name)
' "$device_type") || return $?
    # Only a successful boot confers ownership if two callers select the same device.
    xcrun simctl boot "$SIMULATOR_ID" || return $?
    SIMULATOR_BOOTED=1
  fi
}

simulator_command() {
  local device_type=$1
  if command -v simbox >/dev/null 2>&1; then
    SIMULATOR_ID='{udid}'
    SIMULATOR_COMMAND=(simbox run --type "$device_type" --)
  else
    simulator_acquire "$device_type"
    # Consumed by the sourcing test wrapper.
    # shellcheck disable=SC2034
    SIMULATOR_COMMAND=(env)
  fi
}
