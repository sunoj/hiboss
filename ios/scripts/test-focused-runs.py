#!/usr/bin/env python3
# Exercise component test entry points with inert build and simulator commands.
# A missing selection must fail before any simulator, Xcode or build activity.
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parent
RUNNERS = {
    'settings': ['Test Phone'],
    'media': [],
    'box': ['test-device', 'test-without-building'],
    'share': ['test-device', 'test'],
    'message-attachment': ['test'],
    'today': [],
}


class FocusedRunTests(unittest.TestCase):
    def invoke(self, name, *options, args=None):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            log = root / 'commands'
            for tool in ('xcodebuild', 'simbox', 'xcrun'):
                fake = root / tool
                fake.write_text('#!/bin/bash\necho "$0 $*" >> "$COMMAND_LOG"\n')
                fake.chmod(0o755)
            result = subprocess.run(
                ['/bin/bash', str(SCRIPTS / f'{name}-tests.sh'), str(root / 'result'),
                 *(RUNNERS[name] if args is None else args), *options],
                env=dict(os.environ, PATH=f'{root}:/usr/bin:/bin', COMMAND_LOG=str(log)),
                capture_output=True, text=True, check=False)
            return result, log.read_text() if log.exists() else ''

    def test_unfiltered_or_empty_selection_is_rejected_before_launch(self):
        for runner in RUNNERS:
            for args in ([], ['-quiet'], ['-only-testing:'], ['-only-testing:HiBossUITests']):
                with self.subTest(runner=runner, args=args):
                    result, commands = self.invoke(runner, *args)
                    self.assertEqual(commands, '')
                    self.assertEqual(result.returncode, 64)
                    self.assertIn('-only-testing:', result.stderr)

    def test_explicit_selections_are_forwarded(self):
        for runner in RUNNERS:
            with self.subTest(runner=runner):
                ui = '-only-testing:HiBossUITests/SettingsNavigationUITests'
                result, commands = self.invoke(runner, '-only-testing:HiBossTests', ui)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('-only-testing:HiBossTests ' + ui, commands)

    def test_documented_full_suite_and_build_only_are_preserved(self):
        exclude = '-skip-testing:HiBossUITests/UXTourUITests'
        result, commands = self.invoke('today', exclude)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(exclude, commands)
        result, commands = self.invoke('box', args=['test-device', 'build'])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('xcodebuild build ', commands)


if __name__ == '__main__':
    unittest.main()
