#!/bin/bash
# Validate the selection before a component wrapper leases a simulator or invokes Xcode.
# Release and explicitly requested full runs have their own selections.

require_test_selection() {
  local option selected=false
  for option in "$@"; do
    case "$option" in
      -only-testing:HiBossTests|-only-testing:HiBossTests/?*|-only-testing:HiBossUITests/?*)
        selected=true ;;
      -only-testing:*) selected=false; break ;;
    esac
  done
  if [[ $selected != true ]]; then
    echo 'Specify -only-testing:HiBossTests or -only-testing:HiBossUITests/<class>[/<method>].' >&2
    return 64
  fi
}
