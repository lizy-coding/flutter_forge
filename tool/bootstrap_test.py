#!/usr/bin/env python3
"""Run developer setup scripts in an isolated workspace with fake SDK commands."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parent.parent


class BootstrapTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='forge setup ')
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name).resolve()
        self.root = self.base / 'workspace with spaces'
        (self.root / 'tool').mkdir(parents=True)
        (self.root / 'apps/flutter_forge/lib').mkdir(parents=True)
        (self.root / '.githooks').mkdir()
        for name in ('bootstrap.sh', 'check_environment.sh'):
            shutil.copyfile(ROOT / 'tool' / name, self.root / 'tool' / name)
        for name in ('pubspec.yaml', 'pubspec.lock'):
            (self.root / name).touch()
        commands = self.base / 'bin'
        commands.mkdir()
        self.log = self.base / 'commands.jsonl'
        stub = f'#!{sys.executable}\n' + '''import json, os, pathlib, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
with open(os.environ['FORGE_SETUP_LOG'], 'a') as stream:
    stream.write(json.dumps([name, args, os.getcwd()]) + '\\n')
if name == 'dart' and args[:1] == ['analyze']:
    if not pathlib.Path(args[1]).is_dir():
        sys.exit(64)
    if os.environ.get('FORGE_SETUP_WARN'):
        print('1 warning found')
        sys.exit(2)
    print('No issues found')
elif name == 'flutter' and args == ['pub', 'get']:
    sys.exit(int(os.environ.get('FORGE_SETUP_PUB_EXIT', '0')))
elif name == 'flutter' and args == ['analyze']:
    if os.environ.get('FORGE_SETUP_ERROR'):
        print('error • Fixture analysis error')
        sys.exit(1)
    print('warning • Fixture analysis warning')
    sys.exit(1)
else:
    print(name + ' fixture version')
'''
        for name in ('flutter', 'dart', 'node', 'npm', 'git', 'xcodebuild', 'java'):
            path = commands / name
            path.write_text(stub)
            path.chmod(0o755)
        self.env = dict(os.environ, PATH=f'{commands}:/usr/bin:/bin',
                        FORGE_SETUP_LOG=str(self.log))
        for key in ('ANDROID_HOME', 'ANDROID_SDK_ROOT', 'FORGE_SETUP_WARN',
                    'FORGE_SETUP_ERROR', 'FORGE_SETUP_PUB_EXIT'):
            self.env.pop(key, None)

    def run_script(self, name='bootstrap.sh', **env):
        return subprocess.run(['bash', str(self.root / 'tool' / name)],
                              cwd=self.base, env=dict(self.env, **env),
                              capture_output=True, text=True, timeout=20)

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_bootstrap_from_outside_workspace_uses_app_source(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(['dart', ['analyze', 'apps/flutter_forge/lib/'], str(self.root)],
                      self.calls())
        self.assertIn(['git', ['config', 'core.hooksPath', '.githooks'], str(self.root)],
                      self.calls())
        self.assertIn('(cd apps/flutter_forge && flutter run)', result.stdout)
        self.assertIn('Android SDK: NOT FOUND', result.stdout)

    def test_analysis_warnings_preserve_minimal_smoke_policy(self):
        result = self.run_script(FORGE_SETUP_WARN='1')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('无 error', result.stdout)
        self.assertIn(['flutter', ['analyze'], str(self.root)], self.calls())

    def test_analysis_errors_fail_bootstrap(self):
        result = self.run_script(FORGE_SETUP_WARN='1', FORGE_SETUP_ERROR='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('发现 1 个 error', result.stdout)
        self.assertNotIn('=== 自举完成 ===', result.stdout)

    def test_dependency_failure_stops_before_hooks_and_smoke(self):
        result = self.run_script(FORGE_SETUP_PUB_EXIT='7')
        self.assertEqual(result.returncode, 7, result.stdout + result.stderr)
        self.assertFalse(any(name == 'git' or args[:1] == ['analyze']
                             for name, args, _ in self.calls()))

    def test_standalone_environment_check_resolves_workspace(self):
        result = self.run_script('check_environment.sh')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('pubspec.yaml: found', result.stdout)

    def test_android_sdk_root_is_optional_and_recognized(self):
        result = self.run_script('check_environment.sh', ANDROID_SDK_ROOT=str(self.base))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('Android SDK: found', result.stdout)


if __name__ == '__main__':
    unittest.main()
