import argparse
from contextlib import nullcontext
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import automation as a
import android_gpu_driver as gpu


def events(*items):
    return '\n'.join(json.dumps(item) for item in items)


def completed(result='success', skipped=False):
    return events({'type': 'testDone', 'testID': 1, 'result': result, 'skipped': skipped, 'hidden': False},
                  {'type': 'done', 'success': result == 'success'})


class CatalogTest(unittest.TestCase):
    def test_android_gcode_profiling_uses_device_vm_service(self):
        catalog = a.load_catalog()
        for case in ('gcode-spatial', 'gcode-refresh'):
            android, _, _ = a.command_for(catalog[case], 'android', device='android-id')
            self.assertEqual(Path(android[1]).name, 'android_gpu_driver.py')
            self.assertIn(catalog[case]['targets'][0], android)
            with patch.object(a.sys, 'platform', 'darwin'):
                mac, _, _ = a.command_for(catalog[case], 'macos')
                self.assertNotIn('--no-dds', mac)
        smoke, _, _ = a.command_for(catalog['smoke'], 'android', device='android-id')
        self.assertNotIn('--no-dds', smoke)

    def test_caption_specialist_does_not_expand_default_lifecycle_or_smoke(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(a.sys, 'platform', 'win32'):
            exe = Path(directory) / 'app.exe'
            exe.touch()
            catalog = a.load_catalog()
            command, _, _ = a.command_for(catalog['windows-caption'], 'windows', exe=exe, output=Path(directory))
            self.assertEqual(command[-2:], ['--cases', 'caption_controls'])
            command, _, _ = a.command_for(catalog['windows-lifecycle'], 'windows', exe=exe, output=Path(directory))
            self.assertNotIn('--cases', command)
            with self.assertRaises(a.Blocked):
                a.command_for(catalog['windows-start-menu-observation'], 'windows', ready=['interactive-start-menu-observer'])

    def test_all_integration_entries_are_registered_once(self):
        catalog = a.load_catalog()
        self.assertEqual(catalog['smoke']['targets'], ['integration_test/app_test.dart'])
        self.assertNotIn('requirements', catalog['smoke'])
        self.assertNotIn('defines', catalog['smoke'])

    def test_platform_adapters_share_one_native_entry(self):
        case = a.load_catalog()['smoke']
        for platform, host in [('windows', 'win32'), ('macos', 'darwin'), ('android', 'linux')]:
            with self.subTest(platform=platform), patch.object(a.sys, 'platform', host):
                command, cwd, evidence = a.command_for(case, platform, device='android-id')
                self.assertIn('integration_test/app_test.dart', command)
                self.assertEqual(evidence, 'native-integration')
                self.assertEqual(cwd, a.APP)
        for platform, flag, evidence in [('local', None, 'simulated-platform-widget'), ('web', 'chrome', 'chrome-widget')]:
            command, _, kind = a.command_for(case, platform)
            self.assertIn('test/automation/smoke_test.dart', command)
            self.assertEqual(kind, evidence)
            if flag:
                self.assertIn(flag, command)

    def test_wrong_host_missing_device_and_hardware_are_blocked(self):
        catalog = a.load_catalog()
        with patch.object(a.sys, 'platform', 'darwin'):
            with self.assertRaises(a.Blocked):
                a.command_for(catalog['smoke'], 'windows')
        for device in [None, 'macos', 'windows', 'chrome']:
            with self.assertRaises(a.Blocked):
                a.command_for(catalog['smoke'], 'android', device=device)
        with self.assertRaises(a.Blocked):
            a.command_for(catalog['ble'], 'android', device='android-id')

    def test_posted_close_is_explicit_and_keeps_a_distinct_evidence_kind(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(a.sys, 'platform', 'win32'):
            exe = Path(directory) / 'app.exe'
            exe.touch()
            command, _, evidence = a.command_for(a.load_catalog()['windows-posted-close'], 'windows', exe=exe)
            self.assertEqual(evidence, 'native-posted-close')
            self.assertEqual(command[-2:], ['-Iterations', '2'])
            self.assertNotIn('-Command', command)

    def test_device_id_must_really_be_android(self):
        probe = subprocess.CompletedProcess([], 0, json.dumps([{'id': 'chosen', 'targetPlatform': 'darwin'}]), '')
        with patch.object(a.subprocess, 'run', return_value=probe):
            with self.assertRaises(a.Blocked):
                a.verify_android_device('chosen')
        probe.stdout = json.dumps([{'id': 'chosen', 'targetPlatform': 'android-arm64'}])
        with patch.object(a.subprocess, 'run', return_value=probe):
            a.verify_android_device('chosen')

    def test_unregistered_integration_and_duplicate_execution_fail_catalog_validation(self):
        catalog = list(a.load_catalog().values())
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'tool').mkdir()
            for case in catalog:
                for target in case['targets'] + ([case['widget_target']] if 'widget_target' in case else []):
                    base = root / 'apps/flutter_forge' if target.startswith(('integration_test/', 'test/')) else root
                    file = base / target
                    file.parent.mkdir(parents=True, exist_ok=True)
                    file.touch()
            file = root / 'tool/automation_catalog.json'
            file.write_text(json.dumps({'schema':'flutter_forge.automation.v1', 'cases':catalog}), encoding='utf-8')
            extra = root / 'apps/flutter_forge/integration_test/forgotten_test.dart'
            extra.touch()
            with self.assertRaisesRegex(ValueError, 'Integration catalog drift'):
                a.load_catalog(root)
            extra.unlink()
            duplicate = {**catalog[0], 'id': 'duplicate'}
            file.write_text(json.dumps({'schema':'flutter_forge.automation.v1', 'cases':catalog + [duplicate]}), encoding='utf-8')
            with self.assertRaisesRegex(ValueError, 'Duplicate integration execution'):
                a.load_catalog(root)

    def test_cli_runs_smoke_once_even_when_selected_twice(self):
        with tempfile.TemporaryDirectory() as directory, patch('builtins.print'), patch.object(a, 'run_case',
                return_value={'id':'smoke','status':'PASS'}) as run:
            output = Path(directory) / 'report'
            self.assertEqual(a.main(['run', '--case', 'smoke', '--case', 'smoke', '--output', str(output)]), 0)
            self.assertEqual(run.call_count, 1)
            self.assertEqual(json.loads((output / 'result.json').read_text())['status'], 'PASS')


def playback(count):
    return {'frame_count': count, 'frame_build_times': [3000] * count,
            'frame_rasterizer_times': [2200] * count}


class IsolatedDriverTest(unittest.TestCase):
    def test_unreadable_apk_stops_before_install(self):
        badging = f"package: name='{gpu.PACKAGE}' versionCode='1'\napplication-debuggable"
        with patch.object(gpu, 'sdk_tools', return_value=('fake-adb', 'fake-aapt')), \
             patch.object(gpu.subprocess, 'check_output', side_effect=[badging, '', 'Success']) as probe, \
             patch.object(gpu.subprocess, 'run') as driver, \
             patch.object(Path, 'read_bytes', side_effect=OSError('unreadable')), \
             self.assertRaisesRegex(OSError, 'unreadable'):
            gpu.drive('test-phone', Path('unreadable.apk'), Path('unused-output'))
        self.assertFalse(any('install' in c.args[0] for c in probe.call_args_list))
        driver.assert_not_called()

    def test_driver_cleans_only_its_own_forward_and_installation(self):
        for outcome in ('success', 'timeout', 'replaced', 'cleanup-failure'):
            with self.subTest(outcome=outcome), tempfile.TemporaryDirectory() as folder:
                apk = Path(folder) / 'profile.apk'
                apk.write_bytes(b'test fixture')
                digest = hashlib.sha256(apk.read_bytes()).hexdigest()
                commands = []
                replaced = outcome == 'replaced'

                def fake_output(command, **_):
                    if command[0] == 'fake-aapt':
                        return f"package: name='{gpu.PACKAGE}' versionCode='1'\napplication-debuggable"
                    self.assertEqual(command[:3], ['fake-adb', '-s', 'test-phone'])
                    args = command[3:]
                    commands.append(args)
                    if args[0] == 'install':
                        return 'Success'
                    if 'uninstall' in args:
                        return 'Failure [not removed]' if outcome == 'cleanup-failure' else 'Success'
                    if args[:3] == ['shell', 'pm', 'path']:
                        return 'package:/data/app/fixture/base.apk'
                    if args[:2] == ['shell', 'sha256sum']:
                        return 'other' if replaced and ['forward', '--remove', 'tcp:8888'] in commands else digest
                    if args[0] == 'exec-out':
                        return json.dumps({'pid': 123, 'uri': 'http://127.0.0.1:7777/'})
                    if args[:2] == ['shell', 'pidof']:
                        return '123'
                    if args[:2] == ['forward', 'tcp:0']:
                        return '8888'
                    return ''

                timeout = subprocess.TimeoutExpired('dart', 100) if outcome in ('timeout', 'replaced') else None
                expected = self.assertRaises(subprocess.TimeoutExpired) if timeout else nullcontext()
                if outcome == 'cleanup-failure':
                    expected = self.assertRaisesRegex(RuntimeError, 'cleanup')
                with patch.object(gpu, 'sdk_tools', return_value=('fake-adb', 'fake-aapt')), \
                     patch.object(gpu.shutil, 'which', return_value='fake-dart'), \
                     patch.object(gpu.subprocess, 'check_output', side_effect=fake_output), \
                     patch.object(gpu.subprocess, 'run', side_effect=timeout,
                                  return_value=subprocess.CompletedProcess([], 0, '', '')), expected:
                    gpu.drive('test-phone', apk, Path(folder))
                self.assertIn(['install', '--user', '0', apk], commands)
                self.assertIn(['shell', 'am', 'start', '--user', '0', '-W', '-n',
                               gpu.PACKAGE + '/com.forge.forest.MainActivity'], commands)
                self.assertIn(['forward', '--remove', 'tcp:8888'], commands)
                self.assertEqual([c for c in commands if 'uninstall' in c],
                                 [] if replaced else [['shell', 'pm', 'uninstall', '--user', '0', gpu.PACKAGE]])

    def test_refuses_release_or_existing_test_installation_before_install(self):
        for package in ('com.forge.forest', gpu.PACKAGE):
            badging = f"package: name='{package}' versionCode='1'\napplication-debuggable"
            with patch.object(gpu, 'sdk_tools', return_value=('fake-adb', 'fake-aapt')), \
                 patch.object(gpu.subprocess, 'check_output',
                              side_effect=[badging, 'package:' + gpu.PACKAGE]) as probe, \
                 self.assertRaises(RuntimeError):
                gpu.drive('test-phone', Path('unused.apk'), Path('unused-output'))
            self.assertEqual(probe.call_count, 2 if package == gpu.PACKAGE else 1)


class ResultTest(unittest.TestCase):
    def test_incomplete_or_corrupt_profile_timings_fail(self):
        for field, value in [('frame_count', True), ('frame_count', 3),
                             ('frame_build_times', None), ('frame_build_times', [0, -1]),
                             ('frame_rasterizer_times', [0, True]), ('frame_rasterizer_times', [500])]:
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                a.profile_frame_count('gcode-refresh', {'gcodePlayback': {**playback(2), field: value}})

    def test_gpu_driver_accepts_only_current_local_process(self):
        raw = json.dumps({'pid': 123, 'uri': 'http://127.0.0.1:7777/'})
        self.assertEqual(gpu.endpoint(raw, '123').port, 7777)
        with self.assertRaises(ValueError):
            gpu.endpoint(raw, '456')
        with self.assertRaises(ValueError):
            gpu.endpoint(raw.replace('127.0.0.1', 'example.invalid'), '123')

    @patch.object(a, 'verify_android_device')
    def test_spatial_driver_requires_disposal_and_no_post_disposal_draws(self, _verify):
        args = argparse.Namespace(platform='android', device='android-id', exe=None, ready=[])
        for disposed, after in [(False, 52), (True, 53), (True, 52.0)]:
            with tempfile.TemporaryDirectory() as directory:
                def execute(command, cwd, log, timeout):
                    folder = log.with_suffix('.driver')
                    folder.mkdir()
                    (folder / 'integration_response_data.json').write_text(json.dumps({
                        'spatialPlayback': playback(46),
                        'spatialScene': {'resource_controller_disposed': disposed,
                                         'render_calls': 52, 'calls_after_dispose': after},
                    }), encoding='utf-8')
                    return 0
                result = a.run_case(a.load_catalog()['gcode-spatial'], args, Path(directory), execute)
                self.assertEqual(result['status'], 'FAIL')

    @patch.object(a, 'verify_android_device')
    def test_profile_requires_device_frame_evidence(self, _verify):
        args = argparse.Namespace(platform='android', device='android-id', exe=None, ready=[])
        for case, key in [('gcode-spatial', 'spatialPlayback'), ('gcode-refresh', 'gcodePlayback')]:
            for count in [None, 0, 47]:
                with tempfile.TemporaryDirectory() as directory:
                    def execute(command, cwd, log, timeout):
                        if count is not None:
                            folder = log.with_suffix('.driver')
                            folder.mkdir()
                            (folder / 'integration_response_data.json').write_text(
                                json.dumps({key: playback(count), 'spatialScene': {
                                    'resource_controller_disposed': True, 'render_calls': 52,
                                    'calls_after_dispose': 52}}), encoding='utf-8')
                        return 0
                    result = a.run_case(a.load_catalog()[case], args, Path(directory), execute)
                    self.assertEqual(result['status'], 'PASS' if count else 'FAIL')

    def test_flutter_report_requires_executed_success(self):
        for text, status in [(completed(), 'PASS'), (completed(skipped=True), 'BLOCKED'),
                             (completed('failure'), 'FAIL'), ('All tests passed!', 'FAIL'),
                             (events({'type': 'done', 'success': True}), 'FAIL'),
                             (completed() + '\n' + events({'type': 'error'}), 'FAIL')]:
            with self.subTest(status=status, text=text):
                self.assertEqual(a.flutter_result(text)[0], status)

    def test_hidden_loader_does_not_count_as_executed_test(self):
        text = events({'type':'testDone', 'testID':1, 'result':'success', 'hidden':True},
                      {'type':'done', 'success':True})
        self.assertEqual(a.flutter_result(text)[0], 'FAIL')

    def test_runner_keeps_failure_and_all_skip_even_if_process_exits_zero(self):
        case = a.load_catalog()['smoke']
        args = argparse.Namespace(platform='local', device=None, exe=None, ready=[])
        for text, expected in [(completed(), 'PASS'), (completed(skipped=True), 'BLOCKED'), (completed('failure'), 'FAIL')]:
            with self.subTest(expected=expected), tempfile.TemporaryDirectory() as directory:
                def execute(command, cwd, log, timeout):
                    log.write_text(text, encoding='utf-8')
                    return 0
                result = a.run_case(case, args, Path(directory), execute=execute)
                self.assertEqual(result['status'], expected)
                self.assertEqual(result['evidence'], 'simulated-platform-widget')

    def test_timeout_is_a_failure_and_missing_executable_is_blocked(self):
        args = argparse.Namespace(platform='local', device=None, exe=None, ready=[])
        case = a.load_catalog()['smoke']
        for error, status in [(FileNotFoundError('flutter'), 'BLOCKED'),
                              (subprocess.TimeoutExpired(['flutter'], 1), 'FAIL')]:
            with tempfile.TemporaryDirectory() as directory:
                def execute(*_):
                    raise error
                self.assertEqual(a.run_case(case, args, Path(directory), execute)['status'], status)

    def test_incomplete_output_is_failure_not_an_environment_block(self):
        args = argparse.Namespace(platform='local', device=None, exe=None, ready=[])
        with tempfile.TemporaryDirectory() as directory:
            result = a.run_case(a.load_catalog()['smoke'], args, Path(directory), execute=lambda *_: 0)
            self.assertEqual(result['status'], 'FAIL')

    def test_interrupt_stops_later_cases_and_preserves_a_partial_report(self):
        with tempfile.TemporaryDirectory() as directory, patch('builtins.print'), patch.object(a, 'run_case', side_effect=KeyboardInterrupt) as run:
            output = Path(directory) / 'report'
            code = a.main(['run', '--case', 'smoke', '--case', 'windows-log-tests', '--output', str(output)])
            self.assertEqual(code, 130)
            self.assertEqual(run.call_count, 1)
            report = json.loads((output / 'result.json').read_text())
            self.assertEqual([r['status'] for r in report['runs']], ['FAIL', 'NOT_RUN'])

    def test_command_resolution_keeps_argument_boundaries_without_a_shell(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(a.shutil, 'which', return_value='/tools with spaces/python.exe'):
            with patch.object(a.subprocess, 'Popen') as launch:
                launch.return_value.wait.return_value = 0
                a.run_owned(['python', '-m', 'unittest', 'a path/test.py'], Path(directory),
                            Path(directory) / 'log', 1)
                self.assertEqual(launch.call_args.args[0], ['/tools with spaces/python.exe', '-m', 'unittest', 'a path/test.py'])
                self.assertFalse(launch.call_args.kwargs.get('shell', False))

    def test_batch_dispatch_is_narrow_and_rejects_expansion(self):
        with patch.object(a.shutil, 'which', return_value='C:/SDK 中文/flutter.bat'):
            command = a.launch_command(['flutter', 'test', 'a&b (test)!^.dart'], windows=True)
            self.assertIn('/d /v:off /s /c', command)
            self.assertIn('"a&b (test)!^.dart"', command)
            with self.assertRaises(a.Blocked):
                a.launch_command(['flutter', '%PATH%'], windows=True)
        with patch.object(a.shutil, 'which', return_value='C:/tools/python.exe'):
            self.assertEqual(a.launch_command(['python', 'x&y'], windows=True), ['C:/tools/python.exe', 'x&y'])

    def test_windows_prefers_batch_beside_resolved_unix_flutter(self):
        with tempfile.TemporaryDirectory(prefix='SDK 中文 ') as directory:
            script = Path(directory) / 'flutter'
            script.write_text('#!/bin/sh\n', encoding='utf-8')
            with patch.object(a.shutil, 'which', return_value=str(script)):
                with self.assertRaises(a.Blocked):
                    a.launch_command(['flutter', '--version'], windows=True)
                script.with_suffix('.bat').write_text('@echo off\n', encoding='utf-8')
                command = a.launch_command(['flutter', '--version'], windows=True)
                self.assertIn(str(script) + '.bat', command)
                self.assertIn('/d /v:off /s /c', command)
                self.assertEqual(a.launch_command(['flutter', '--version'], windows=False),
                                 [str(script), '--version'])

    @unittest.skipUnless(a.os.name == 'nt', 'Windows CMD execution requires Windows')
    def test_actual_windows_batch_arguments_and_failure_exit(self):
        with tempfile.TemporaryDirectory(prefix='forge 中文 ') as directory:
            root = Path(directory)
            script = root / 'echo args.cmd'
            script.write_text('@echo off\n' + '"' + a.sys.executable + '" -c "import sys,json;print(json.dumps(sys.argv[1:]))" %*\nexit /b 7\n', encoding='utf-8')
            arguments = ['a path', '中文', 'a&b', '(value)', '!literal', '^value']
            log = root / 'run.log'
            self.assertEqual(a.run_owned([str(script), *arguments], root, log, 15), 7)
            lines = log.read_text(encoding='utf-8').splitlines()
            self.assertEqual(json.loads(lines[0]), arguments)

    def test_owned_process_timeout_is_terminated_and_reported(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(subprocess.TimeoutExpired):
                a.run_owned([a.sys.executable, '-c', 'import time; time.sleep(60)'],
                            Path(directory), Path(directory) / 'process.log', .1)



if __name__ == '__main__':
    unittest.main()
