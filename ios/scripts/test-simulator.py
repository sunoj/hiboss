#!/usr/bin/env python3
# Hermetic regression tests for simulator ownership and failure cleanup.
# Uses fake simctl/simbox commands; never contacts CoreSimulator.
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

HELPER = Path(__file__).with_name('simulator.sh').resolve()


class SimulatorTests(unittest.TestCase):
    def run_case(self, booted=False, pooled=False, failure=False, spare=False):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            log = root / 'commands'
            fake = root / 'xcrun'
            fake.write_text('''#!/bin/bash
printf '%s\\n' "$*" >> "$COMMAND_LOG"
if [[ $* == 'simctl list devices available --json' ]]; then
  if [[ $BOOTED == 1 ]]; then
    devices='{"name":"Test Phone","udid":"test-device","state":"Booted"}'
  else
    devices='{"name":"Test Phone","udid":"test-device","state":"Shutdown"}'
  fi
  if [[ $SPARE == 1 ]]; then
    devices+=',{"name":"Test Phone","udid":"spare","state":"Shutdown"}'
  fi
  echo '{"devices":{"runtime":['"$devices"']}}'
fi
''')
            fake.chmod(0o755)
            if pooled:
                simbox = root / 'simbox'
                simbox.write_text('''#!/bin/bash
printf '%s\\n' "$*" >> "$COMMAND_LOG"
if [[ $1 == lease ]]; then echo 'test-lease test-device'; fi
''')
                simbox.chmod(0o755)
            env = dict(os.environ, PATH=f'{root}:/usr/bin:/bin',
                       COMMAND_LOG=str(log), BOOTED=str(int(booted)), SPARE=str(int(spare)))
            result = subprocess.run(
                ['/bin/bash', '-c', 'set -euo pipefail; source "$1"; '
                 'simulator_acquire "Test Phone"; echo "use $SIMULATOR_ID" >> "$COMMAND_LOG"; '
                 'exit "$2"',
                 'test', str(HELPER), '7' if failure else '0'],
                env=env, check=False, capture_output=True, text=True)
            if booted and not spare and not pooled:
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('No shutdown simulator', result.stderr)
            else:
                self.assertEqual(result.returncode, 7 if failure else 0)
            return log.read_text()

    def test_command_prefix_is_safe_with_bash_nounset(self):
        result = subprocess.run(
            ['/bin/bash', '-c', 'set -euo pipefail; source "$1"; '
             'simulator_acquire() { :; }; simulator_command "Test Phone"; '
             '"${SIMULATOR_COMMAND[@]}" true', 'test', str(HELPER)],
            env=dict(os.environ, PATH='/usr/bin:/bin'), check=False)
        self.assertEqual(result.returncode, 0)

    def test_fallback_releases_device_after_success(self):
        commands = self.run_case()
        self.assertIn('simctl boot test-device\n', commands)
        self.assertIn('simctl shutdown test-device\n', commands)

    def test_fallback_releases_device_after_failure(self):
        self.assertIn('simctl shutdown test-device\n', self.run_case(failure=True))

    def test_fallback_preserves_already_booted_device(self):
        commands = self.run_case(booted=True, spare=True)
        self.assertIn('use spare', commands)
        self.assertNotIn('use test-device', commands)
        self.assertNotIn('simctl boot test-device\n', commands)
        self.assertNotIn('simctl shutdown test-device\n', commands)

    def test_no_idle_device_refuses_without_using_the_active_one(self):
        commands = self.run_case(booted=True)
        self.assertEqual(commands.splitlines(), ['simctl list devices available --json'])

    def test_pool_lease_is_released_after_failure(self):
        commands = self.run_case(pooled=True, failure=True)
        self.assertIn('lease --type Test Phone\n', commands)
        self.assertIn('release test-lease\n', commands)
        self.assertNotIn('simctl', commands)


if __name__ == '__main__':
    unittest.main()
