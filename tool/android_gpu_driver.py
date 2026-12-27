"""Run an isolated Android profile test and return Flutter Driver's own report."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import time
from urllib.parse import urlsplit

APP = Path(__file__).resolve().parents[1] / 'apps/flutter_forge'
PACKAGE = 'com.forge.forest.gpucheck'
TARGETS = ('integration_test/gcode_spatial_test.dart', 'integration_test/gcode_refresh_test.dart')


def sdk_tools():
    sdk = Path(os.environ.get('ANDROID_HOME') or os.environ.get('ANDROID_SDK_ROOT')
               or Path.home() / 'Library/Android/sdk')
    suffix = '.exe' if os.name == 'nt' else ''
    versions = sorted((sdk / 'build-tools').iterdir(),
                      key=lambda p: tuple(int(x) for x in p.name.split('.') if x.isdigit()))
    return sdk / 'platform-tools' / ('adb' + suffix), versions[-1] / ('aapt' + suffix)


def endpoint(raw, pid):
    info = json.loads(raw)
    uri = urlsplit(info['uri'])
    if (str(info['pid']) != pid or not pid.isdigit() or uri.scheme != 'http'
            or uri.hostname not in ('localhost', '127.0.0.1', '::1') or not uri.port
            or uri.username or uri.query or uri.fragment):
        raise ValueError('Expected the current test process and a loopback VM service')
    return uri


def drive(device, apk, output):
    adb, aapt = sdk_tools()
    badging = subprocess.check_output([aapt, 'dump', 'badging', apk], text=True)
    if not badging.startswith(f"package: name='{PACKAGE}' ") or 'application-debuggable' not in badging:
        raise RuntimeError('Refusing to install a non-test APK')
    if (output / 'integration_response_data.json').exists():
        raise RuntimeError('Expected a new report directory')

    def call(*args, timeout=20):
        return subprocess.check_output([adb, '-s', device, *args], text=True, timeout=timeout).strip()

    if call('shell', 'pm', 'list', 'packages', '--user', '0', '-u', PACKAGE):
        raise RuntimeError('Existing GPU test installation; refusing to overwrite it')
    digest = hashlib.sha256(apk.read_bytes()).hexdigest()
    print('Installing isolated GPU test APK', flush=True)
    installed = call('install', '--user', '0', apk, timeout=120)
    if 'Success' not in installed:
        raise RuntimeError('GPU test installation failed')

    def owns_install():
        path = call('shell', 'pm', 'path', '--user', '0', PACKAGE).removeprefix('package:')
        return (re.fullmatch(r'/[a-zA-Z0-9_./=+~-]+/base\.apk', path)
                and call('shell', 'sha256sum', path).split()[0] == digest)

    try:
        if not owns_install():
            raise RuntimeError('Test APK identity mismatch')
        call('shell', 'am', 'start', '--user', '0', '-W', '-n', PACKAGE + '/com.forge.forest.MainActivity')
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            raw = call('exec-out', 'run-as', PACKAGE, 'cat', 'code_cache/forge-driver.json')
            if not raw.startswith('{'):
                raw = call('exec-out', 'run-as', PACKAGE, 'cat', 'cache/forge-driver.json')
            if raw.startswith('{'):
                uri = endpoint(raw, call('shell', 'pidof', PACKAGE))
                break
            time.sleep(.25)
        else:
            raise RuntimeError('No endpoint from the GPU test process')
        port = call('forward', 'tcp:0', f'tcp:{uri.port}')
        if not port.isdigit():
            raise RuntimeError('Unable to forward the test VM service')
        try:
            env = dict(os.environ, VM_SERVICE_URL=f'http://127.0.0.1:{port}{uri.path}',
                       FLUTTER_TEST_OUTPUTS_DIR=str(output.resolve()))
            # Driver diagnostics may contain the private VM URI. Never log it.
            result = subprocess.run([shutil.which('dart') or 'dart',
                                     '--packages=../../.dart_tool/package_config.json',
                                     'test_driver/scene_diagnostics.dart'], cwd=APP, env=env,
                                    text=True, capture_output=True, timeout=100)
            print(re.sub(r'(?:https?|wss?)://\S+', '[local service]',
                         result.stdout + result.stderr), flush=True)
            result.check_returncode()
        finally:
            call('forward', '--remove', 'tcp:' + port)
    finally:
        if owns_install():
            # Our ownership check covers user 0 only, even on multi-user phones.
            removed = call('shell', 'pm', 'uninstall', '--user', '0', PACKAGE)
            if 'Success' not in removed.splitlines():
                raise RuntimeError('GPU test cleanup failed')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--device', required=True)
    parser.add_argument('--target', choices=TARGETS, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    subprocess.run([shutil.which('flutter') or 'flutter', 'build', 'apk', '--profile',
                    '--target-platform=android-arm64', '--dart-define=FORGE_GPU_TEST=true',
                    '--dart-define=FORGE_AUTOMATION_PLATFORM=android', '--target=' + args.target],
                   cwd=APP, check=True)
    drive(args.device, APP / 'build/app/outputs/flutter-apk/app-profile.apk', args.output)


if __name__ == '__main__':
    main()
