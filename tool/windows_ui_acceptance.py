"""Interactive Windows-only acceptance; never substitutes posted close messages.

Exit 0: covered checks passed (screenshots still require visual review).
Exit 1: failure. Exit 2: blocked desktop/UIA/tool capability. No global process kills.
"""
import argparse
import ctypes
from datetime import datetime
import hashlib
import json
import os
import platform
from pathlib import Path
import re
import subprocess
import sys
import time
import traceback


class Blocked(RuntimeError):
    pass


def caption_target(frame, bounds, action, hit_test):
    """Find an interior point in the DWM button slot confirmed by WM_NCHITTEST."""
    if action not in ('close', 'maximize_restore'):
        raise ValueError('Unsupported caption action')
    left, top, right, bottom = bounds
    width = (right - left) / 3
    slot = 2 if action == 'close' else 1
    expected = 20 if action == 'close' else 9  # HTCLOSE / HTMAXBUTTON
    probes = []
    # DWM bounds may include an invisible frame above the maximized client.
    # Never click HTCLIENT and never replace the physical click with a command.
    for fy in (.5, .75, .25, .875, .125):
        for fx in (.5, .25, .75):
            x = frame[0] + round(left + width * (slot + fx))
            y = frame[1] + round(top + (bottom - top) * fy)
            hit = hit_test(x, y)
            probes.append({'point': [x, y], 'hitTest': hit})
            if hit == expected and all(hit_test(x + dx, y + dy) == expected
                                       for dx, dy in ((-2, 0), (2, 0), (0, -2), (0, 2))):
                return (x, y), probes
    return None, probes


def crash_events(exe, started, pids):
    # Fixed, read-only commands, parameters in the environment. No policy
    # changes, -ExecutionPolicy, script-file loading or Invoke-Expression.
    script = """$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$ids = @($env:FORGE_EVENT_PIDS.Split(',') | ForEach-Object { [long]$_ })
$since = [DateTimeOffset]::Parse($env:FORGE_EVENT_SINCE).LocalDateTime
Start-Sleep -Seconds 5
$events = @(Get-WinEvent -FilterHashtable @{
  LogName='Application'; ProviderName='Application Error'; Id=1000; StartTime=$since
} -ErrorAction SilentlyContinue -ErrorVariable readErrors)
foreach ($readError in $readErrors) {
  if ($readError.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { throw $readError }
}
$matches = @($events | Where-Object {
  $fields = @{}
  ([xml]$_.ToXml()).Event.EventData.Data | ForEach-Object { $fields[$_.Name] = $_.InnerText }
  $eventProcess = if ($fields['ProcessId']) { [Convert]::ToInt64(($fields['ProcessId'] -replace '^0x',''),16) } else { -1 }
  $fields['AppPath'] -ieq $env:FORGE_EVENT_EXE -and $eventProcess -in $ids
} | ForEach-Object { @{recordId=$_.RecordId; time=$_.TimeCreated.ToString('o'); message=$_.Message} })
@{matches=$matches; checkedAt=(Get-Date).ToString('o')} | ConvertTo-Json -Depth 5 -Compress
"""
    result = subprocess.run(['powershell.exe', '-NoProfile', '-NonInteractive', '-Command', script],
        env={**os.environ, 'FORGE_EVENT_EXE': str(exe), 'FORGE_EVENT_SINCE': started,
             'FORGE_EVENT_PIDS': ','.join(str(pid) for pid in pids)},
        capture_output=True, text=True, encoding='utf-8', timeout=30)
    if result.returncode:
        raise RuntimeError('Crash event collection failed: ' + result.stderr.strip())
    payload = json.loads(result.stdout.lstrip('\ufeff'))
    if not isinstance(payload, dict) or not isinstance(payload.get('matches'), list):
        raise ValueError('Invalid crash event response')
    return payload


def process_ids_for_executable(exe):
    script = """$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new()
$ids = @()
foreach ($process in @(Get-Process -Name $env:FORGE_TEST_PROCESS -ErrorAction SilentlyContinue)) {
  if (-not $process.Path) { throw 'Cannot identify a matching process path' }
  if ($process.Path -eq $env:FORGE_TEST_EXE) { $ids += $process.Id }
}
ConvertTo-Json -InputObject @($ids) -Compress
"""
    result = subprocess.run(['powershell.exe', '-NoProfile', '-Command', script],
        env={**os.environ, 'FORGE_TEST_EXE': str(exe), 'FORGE_TEST_PROCESS': exe.stem},
        capture_output=True, text=True, encoding='utf-8', timeout=20)
    if result.returncode:
        raise Blocked('Cannot inspect installed application processes: ' + result.stderr.strip())
    ids = json.loads(result.stdout.lstrip('\ufeff'))
    if not isinstance(ids, list) or any(type(pid) is not int or pid <= 0 for pid in ids):
        raise Blocked('Invalid process inventory')
    return ids


def wait_for_start_menu_acknowledgement(timeout=180):
    if timeout <= 0 or not sys.stdin.isatty():
        raise Blocked('Start Menu observation requires an interactive console and positive timeout')
    import msvcrt
    print('Only launch the test app from Start Menu now; do not use AppsFolder or EXE. '
          f'After the home window appears, return here and press Enter (within {timeout}s): ', flush=True)
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if msvcrt.kbhit():
            key = msvcrt.getwch()
            if key in ('\r', '\n'):
                return
            if key == '\x03':
                raise KeyboardInterrupt()
        time.sleep(.05)
    raise Blocked('Timed out waiting for manual Start Menu confirmation')


def manual_start_menu_pid(exe):
    if process_ids_for_executable(exe):
        raise Blocked('Existing process found; close the tested app normally before a restart round')
    wait_for_start_menu_acknowledgement()
    ids = process_ids_for_executable(exe)
    if len(ids) != 1:
        raise Blocked('Expected exactly one newly launched process for the installed executable')
    return ids[0]


class AttachedProcess:
    """Observe the user-launched PID; never starts or terminates an application."""
    def __init__(self, pid):
        import win32api
        self.pid = pid
        self.handle = win32api.OpenProcess(0x00100000 | 0x1000, False, pid)

    def poll(self):
        import win32event
        import win32process
        return win32process.GetExitCodeProcess(self.handle) if win32event.WaitForSingleObject(self.handle, 0) == 0 else None

    def wait(self, timeout):
        import win32event
        if win32event.WaitForSingleObject(self.handle, int(timeout * 1000)) != 0:
            raise subprocess.TimeoutExpired('observed Start Menu process', timeout)
        return self.poll()

    def close(self):
        self.handle.Close()


def activation_evidence(exe, started):
    # Read only: never enable a disabled channel or interpret no events as PASS.
    script = """$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new()
$since = [DateTimeOffset]::Parse($env:FORGE_TEST_SINCE).LocalDateTime
$patterns = @($env:FORGE_TEST_EXE, [IO.Path]::GetFileName($env:FORGE_TEST_EXE), 'Forest.FlutterForge.LocalTest')
$channels = foreach ($name in @('Microsoft-Windows-AppModel-Runtime/Admin', 'Microsoft-Windows-TWinUI/Operational')) {
  try {
    $log = Get-WinEvent -ListLog $name -ErrorAction Stop
    if (-not $log.IsEnabled) { @{channel=$name;status='DISABLED';events=@()}; continue }
    $readErrors = @()
    $events = @(Get-WinEvent -FilterHashtable @{LogName=$name;StartTime=$since} -MaxEvents 500 -ErrorAction SilentlyContinue -ErrorVariable readErrors)
    foreach ($errorItem in $readErrors) { if ($errorItem.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { throw $errorItem } }
    $matches = @($events | Where-Object {
      $xml = $_.ToXml()
      @($patterns | Where-Object { $xml.IndexOf($_, [StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count -gt 0
    } | ForEach-Object { @{recordId=$_.RecordId;eventId=$_.Id;time=$_.TimeCreated.ToString('o');xml=$_.ToXml()} })
    @{channel=$name;status='READ';mayBeTruncated=($events.Count -eq 500);events=$matches}
  } catch { @{channel=$name;status='UNAVAILABLE';reason=$_.Exception.Message;events=@()} }
}
ConvertTo-Json -InputObject @($channels) -Depth 6 -Compress
"""
    try:
        result = subprocess.run(['powershell.exe', '-NoProfile', '-Command', script],
            env={**os.environ, 'FORGE_TEST_EXE': str(exe), 'FORGE_TEST_SINCE': started},
            capture_output=True, text=True, encoding='utf-8', timeout=30, check=True)
        channels = json.loads(result.stdout.lstrip('\ufeff'))
        if not isinstance(channels, list):
            raise ValueError('Invalid activation event response')
        return {'status': 'COLLECTED', 'channels': channels, 'interpretation': 'REQUIRES_REVIEW'}
    except Exception as error:
        return {'status': 'UNAVAILABLE', 'reason': str(error)}


def wait(predicate, timeout=20):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = predicate()
        if result:
            return result
        time.sleep(.1)
    raise TimeoutError('Timed out waiting for an observed window state')


def validate_application_log(text):
    errors = {
        'window lifecycle': r'Invalid engine handle|Communicating on a dead channel|c0000005',
        'window startup': r'MissingPluginException[^\r\n]*(?:getWindowDefinition|mixin\.one/desktop_multi_window)|getWindowDefinition[^\r\n]*MissingPluginException|(?:startup barrier|启动屏障)[^\r\n]*(?:timed? ?out|timeout|超时)',
        'window readiness': r'Window did not become ready|No native first frame|Native window definition was not registered|startup_failed',
        'accessibility tree': r'Failed to update ui::AXTree',
    }
    for category, pattern in errors.items():
        if re.search(pattern, text, re.I):
            raise AssertionError(f'{category} error in captured application log')


def configure_diagnostics(text):
    warnings = re.findall(r'[^\r\n]*MissingPluginException[^\r\n]*(?:flutter_forge/desktop_host|method configure)[^\r\n]*', text, re.I)
    return {'status': 'OBSERVED_NEEDS_REVIEW' if warnings else 'NOT_OBSERVED' if text.strip() else 'NOT_CAPTURED',
            'warnings': warnings, 'registered': text.count('[desktop_host] registered hwnd='),
            'firstConfigure': text.count('[desktop_host] first configure received hwnd='),
            'interpretation': 'Log observation only; does not establish window damage or full acceptance'}


TREE_TITLE = '三棵树与生命周期'
TREE_ROOT = 'Flutter 三棵树 & 生命周期示例'
OTHER_TITLE = '事件循环与微任务'
OTHER_ROOT = 'Flutter 事件机制学习'


class Session:
    def __init__(self, exe, output, procdump=None, launch_mode='direct'):
        if launch_mode not in ('direct', 'manual-start-menu'):
            raise ValueError('Invalid launch mode')
        from pywinauto import Desktop, keyboard, mouse
        self.desktop, self.keyboard, self.mouse = Desktop(backend='uia'), keyboard, mouse
        self.output, self.monitor = output, None
        self.log = (output / 'application.log').open('w', encoding='utf-8')
        self.owns_process = launch_mode == 'direct'
        self.launch_mode = launch_mode
        try:
            self.process = (subprocess.Popen([str(exe)], cwd=exe.parent,
                              stdout=self.log, stderr=subprocess.STDOUT) if self.owns_process
                            else AttachedProcess(manual_start_menu_pid(exe)))
        except Exception:
            self.log.close()
            raise
        self.pid = self.process.pid
        self.windows_seen = []
        self.procdump = procdump

    def windows(self):
        return self.desktop.windows(process=self.pid, top_level_only=True, visible_only=False)

    def window(self, title):
        return wait(lambda: next((w for w in self.windows()
                                 if w.window_text() == title and w.is_visible()), None))

    def focus(self, window):
        try:
            window.set_focus()
            wait(lambda: ctypes.windll.user32.GetForegroundWindow() == window.handle, 3)
        except Exception as error:
            raise Blocked('Cannot activate target; unlock the interactive desktop/RDP session') from error

    def button(self, window, name):
        self.focus(window)
        try:
            def unique_control():
                candidates = []
                for candidate in window.descendants(control_type='Button'):
                    label = ' '.join(candidate.window_text().split())
                    expected = ' '.join(name.split())
                    # Flutter may combine a semantic label with its visible text.
                    matches = label == expected or label in (f'{expected}. {expected}', f'{expected}。 {expected}')
                    if matches and candidate.is_visible() and candidate.is_enabled():
                        candidates.append(candidate)
                if len(candidates) > 1:
                    labels = [candidate.window_text() for candidate in candidates]
                    raise Blocked(f'Ambiguous UIA button {name}: {labels}')
                return candidates[0] if candidates else None
            control = wait(unique_control, 10)
        except Exception as error:
            (self.output / 'uia.txt').write_text(str(window.descendants()), encoding='utf-8')
            raise Blocked(f'UIA button unavailable: {name}; {error}; inspect uia.txt') from error
        try:
            control.click_input()  # physical input, not InvokePattern or WM_COMMAND
        except Exception as error:
            raise Blocked(f'Physical UIA click unavailable: {name}: {error}') from error

    def picture(self, window, name, activate=True):
        if activate:
            self.focus(window)
        try:
            image = window.capture_as_image()
        except Exception as error:
            raise Blocked('Window screenshot unavailable on this desktop: ' + str(error)) from error
        if image is None:
            raise Blocked('Window screenshot unavailable')
        image.save(self.output / f'{name}.png')
        # A uniform Flutter body is not valid first-frame evidence. This is only
        # a blank-surface guard; screenshots must still be reviewed by a human.
        body = image.crop((0, min(80, image.height // 3), image.width, image.height))
        colors = body.resize((64, 48)).convert('RGB').getcolors(3072)
        if colors is not None and len(colors) < 4:
            raise AssertionError('Uniform/blank client surface')

    def record(self, phase, **fields):
        event = {'phase': phase, 'time': datetime.now().astimezone().isoformat(), **fields}
        with (self.output / 'window-observations.jsonl').open('a', encoding='utf-8') as stream:
            stream.write(json.dumps(event, ensure_ascii=False) + '\n')
        return event

    def text_visible(self, window, text):
        return any(text in c.window_text() and c.is_visible() for c in window.descendants())

    def expect_text(self, window, text):
        wait(lambda: self.text_visible(window, text))

    def expect_focus(self, window, reason):
        # Observe without screenshots/button helpers actively changing focus.
        expected = window.handle
        try:
            wait(lambda: ctypes.windll.user32.GetForegroundWindow() == expected, 5)
        finally:
            actual = ctypes.windll.user32.GetForegroundWindow()
            self.record('focus', reason=reason, expectedHwnd=expected, foregroundHwnd=actual,
                        status='PASS' if actual == expected else 'FAIL')

    def expect_count(self, expected):
        try:
            wait(lambda: len(self.windows()) == expected)
        finally:
            windows = self.windows()
            self.record('window-count', expected=expected, actual=len(windows),
                        status='PASS' if len(windows) == expected else 'FAIL',
                        hwnds=[w.handle for w in windows])

    def open_module(self, main, title=TREE_TITLE, marker=TREE_ROOT, existing=False):
        # Module page toolbar has one unambiguous explicit open action.
        if not self.text_visible(main, marker):
            self.button(main, '基础机制')
            self.button(main, title)
        self.expect_text(main, marker)
        self.record('main-location-before', expectedModule=title, marker=marker,
                    evidence='visible module content; not router instrumentation')
        self.button(main, '在专注窗口打开')
        self.record('open-request', module=title, expectedReuse=existing)
        child = wait(lambda: next((w for w in self.windows() if w.window_text() == title), None))
        self.record('window-created-or-found', module=title, hwnd=child.handle,
                    windowCount=len(self.windows()), expectedReuse=existing)
        wait(lambda: child.is_visible())
        # Reused windows intentionally retain their subpage.
        if not existing:
            self.expect_text(child, marker)
        self.picture(child, f'module-{child.handle}-{time.time_ns()}', activate=False)
        self.record('first-frame-visible', module=title, hwnd=child.handle,
                    evidence='UIA content plus nonuniform screenshot; visual review pending',
                    rootChecked=not existing)
        self.expect_focus(child, 'module-open')
        self.expect_text(main, marker)
        self.record('main-location-after', expectedModule=title, marker=marker,
                    evidence='visible module content; not router instrumentation')
        return child

    def interactive_child(self, child, name):
        self.expect_text(child, TREE_ROOT)
        back = [c for c in child.descendants(control_type='Button')
                if c.window_text().strip() == '返回上一页' and c.is_visible()]
        if len(back) != 1 or back[0].is_enabled():
            raise AssertionError('Module root must have one disabled local back control')
        self.button(child, 'State 生命周期\nStatefulWidget 生命周期 + setState')
        self.expect_text(child, 'Counter: 0')
        self.button(child, 'setState +1')
        self.expect_text(child, 'Counter: 1')
        self.picture(child, name + '-state')

    def caption_close(self, window):
        self.caption_button(window, 'close')

    def caption_button(self, window, action):
        from ctypes import wintypes
        self.focus(window)
        bounds, frame = wintypes.RECT(), wintypes.RECT()
        hwnd = wintypes.HWND(window.handle)
        if ctypes.windll.dwmapi.DwmGetWindowAttribute(hwnd, 5, ctypes.byref(bounds), ctypes.sizeof(bounds)) != 0:
            raise Blocked('Native caption bounds unavailable')
        ctypes.windll.user32.GetWindowRect(hwnd, ctypes.byref(frame))
        if bounds.right <= bounds.left or bounds.bottom <= bounds.top:
            raise Blocked('Native caption bounds invalid')
        if action not in ('close', 'maximize_restore'):
            raise ValueError('Unsupported caption action')
        # Query native hit testing before sending physical input.
        user32 = ctypes.windll.user32
        user32.SendMessageW.argtypes = [wintypes.HWND, wintypes.UINT, ctypes.c_size_t, ctypes.c_ssize_t]
        user32.SendMessageW.restype = ctypes.c_ssize_t
        def hit_test(x, y):
            packed = ((y & 0xffff) << 16) | (x & 0xffff)
            return user32.SendMessageW(hwnd, 0x0084, 0, packed)
        target, probes = caption_target(
            (frame.left, frame.top, frame.right, frame.bottom),
            (bounds.left, bounds.top, bounds.right, bounds.bottom), action, hit_test)
        point = wintypes.POINT()
        user32.GetCursorPos(ctypes.byref(point))
        x, y = target if target else (None, None)
        audit = {'action': action, 'hwnd': window.handle, 'dpi': user32.GetDpiForWindow(hwnd),
                 'frameScreen': [frame.left, frame.top, frame.right, frame.bottom],
                 'captionWindow': [bounds.left, bounds.top, bounds.right, bounds.bottom],
                 'targetScreen': [x, y], 'cursorBefore': [point.x, point.y],
                 'hitTest': hit_test(x, y) if target else None, 'candidateProbes': probes,
                 'zoomedBefore': bool(user32.IsZoomed(hwnd)), 'iconicBefore': bool(user32.IsIconic(hwnd)),
                 'time': datetime.now().astimezone().isoformat()}
        path = self.output / 'caption-clicks.jsonl'
        with path.open('a', encoding='utf-8') as stream:
            stream.write(json.dumps({'phase': 'before', **audit}) + '\n')
        if target is None:
            raise AssertionError('No native caption button hit target; inspect caption-clicks.jsonl')
        self.mouse.click(coords=(x, y))
        user32.GetCursorPos(ctypes.byref(point))
        with path.open('a', encoding='utf-8') as stream:
            stream.write(json.dumps({'phase': 'immediate-after', 'action': action,
                                    'cursorScreen': [point.x, point.y],
                                    'zoomed': bool(user32.IsZoomed(hwnd)),
                                    'iconic': bool(user32.IsIconic(hwnd))}) + '\n')

    def caption_controls(self, window, name):
        from ctypes import wintypes
        user32 = ctypes.windll.user32
        hwnd = wintypes.HWND(window.handle)
        if user32.IsZoomed(hwnd):
            self.caption_button(window, 'maximize_restore')
            wait(lambda: not user32.IsZoomed(hwnd))
        self.picture(window, name + '-restored-before')
        self.caption_button(window, 'maximize_restore')
        wait(lambda: bool(user32.IsZoomed(hwnd)))
        self.picture(window, name + '-maximized')
        self.caption_button(window, 'maximize_restore')
        wait(lambda: not user32.IsZoomed(hwnd))
        self.picture(window, name + '-restored-after')
        return {'hwnd': window.handle, 'maximizeRestore': 'PASS', 'captionVisualReview': 'PENDING'}

    def alt_f4(self, window):
        self.focus(window)
        self.keyboard.send_keys('%{F4}', pause=.1)

    def attach_monitor(self):
        if not self.procdump:
            return
        import winreg
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r'Software\Sysinternals\ProcDump') as key:
                accepted = winreg.QueryValueEx(key, 'EulaAccepted')[0]
            if accepted != 1:
                raise ValueError()
        except Exception as error:
            raise Blocked('Run ProcDump manually and accept its EULA before using --procdump') from error
        self.monitor_log = (self.output / 'procdump.log').open('w', encoding='utf-8')
        self.monitor = subprocess.Popen([str(self.procdump), '-e', '1', '-f', 'C0000005',
            '-ma', '-n', '1', str(self.pid), str(self.output)],
            stdout=self.monitor_log, stderr=subprocess.STDOUT)
        def attached():
            if self.monitor.poll() is not None:
                raise Blocked('ProcDump exited before monitoring was ready')
            text = (self.output / 'procdump.log').read_text(errors='replace')
            return 'Exception monitoring enabled' in text or 'Press Ctrl-C' in text
        wait(attached, 15)

    def finish(self, main, close=True):
        if close and self.process.poll() is None:
            self.caption_close(main)
        code = self.process.wait(timeout=15)
        if code != 0:
            raise AssertionError(f'Application exit code {code}')
        if self.windows():
            raise AssertionError('Owned HWND remains after process exit')
        if self.monitor:
            if self.monitor.wait(timeout=15) != 0:
                raise AssertionError('ProcDump did not exit normally')
            if list(self.output.glob('*.dmp')):
                raise AssertionError('Filtered first-chance dump produced')
        self.log.flush()
        text = (self.output / 'application.log').read_text(encoding='utf-8', errors='replace')
        validate_application_log(text)
        return {'pid': self.pid, 'exitCode': code, 'applicationLogCaptured': bool(text.strip()),
                'firstChance': 'PASS' if self.monitor else 'NOT_RUN',
                'configureDiagnostics': configure_diagnostics(text)}

    def cleanup(self):
        if self.owns_process and self.process.poll() is None:
            self.process.terminate()  # Only this harness's own failed test process.
            self.process.wait(timeout=10)
        if not self.owns_process:
            self.process.close()  # Leave failed user-launched apps available for inspection.
        if self.monitor and self.monitor.poll() is None:
            self.monitor.terminate()
            self.monitor.wait(timeout=10)
        self.log.close()
        if hasattr(self, 'monitor_log'):
            self.monitor_log.close()


DEFAULT_CASES = ['single_window', 'alt_f4_main']
CASES = [*DEFAULT_CASES, 'caption', 'alt_f4_child', 'main_with_child', 'reopen',
         'reuse', 'distinct_modules', 'caption_controls', 'observation']


def run_case(session, case):
    main = session.window('Flutter Forge')
    session.focus(main)
    session.attach_monitor()
    handles = []
    observations = []
    if case == 'single_window':
        def check_main():
            session.expect_count(1)
            for label in ('在专注窗口打开', '管理专注窗口'):
                if session.text_visible(main, label):
                    raise AssertionError(f'Unexpected focus window action: {label}')

        session.expect_text(main, '基础机制')
        check_main()
        session.button(main, '基础机制')
        session.expect_text(main, TREE_TITLE)
        check_main()
        session.button(main, TREE_TITLE)
        session.expect_text(main, TREE_ROOT)
        check_main()
        session.button(main, 'State 生命周期\nStatefulWidget 生命周期 + setState')
        session.expect_text(main, 'Counter: 0')
        session.button(main, 'setState +1')
        session.expect_text(main, 'Counter: 1')
        check_main()
        session.picture(main, 'single-window-state')
        observations.append(session.caption_controls(main, 'main-caption'))
        session.expect_text(main, 'Counter: 1')
        check_main()
    elif case == 'observation':
        for index in range(3):
            session.picture(main, f'preflight-main-{index}')
        child = session.open_module(main)
        handles.append(child.handle)
        session.interactive_child(child, 'preflight')
        observations.append({'continuousCaptures': 3, 'freshControlClick': 'PASS', 'visualReview': 'PENDING'})
    elif case == 'caption':
        session.caption_close(main)
    elif case == 'alt_f4_main':
        session.alt_f4(main)
    elif case == 'caption_controls':
        observations.append(session.caption_controls(main, 'main-caption'))
        child = session.open_module(main)
        handles.append(child.handle)
        session.interactive_child(child, 'caption-child')
        observations.append(session.caption_controls(child, 'child-caption'))
    elif case == 'distinct_modules':
        first = session.open_module(main)
        second = session.open_module(main, OTHER_TITLE, OTHER_ROOT)
        handles = [first.handle, second.handle]
        if len(set(handles)) != 2:
            raise AssertionError('Different modules reused the same HWND')
        session.expect_count(3)
        session.expect_text(first, TREE_ROOT)
        session.expect_text(second, OTHER_ROOT)
    else:
        child = session.open_module(main)
        handles.append(child.handle)
        session.expect_count(2)
        session.interactive_child(child, 'first')
        if case in ('alt_f4_child', 'reopen'):
            closed_handle = child.handle
            if case == 'alt_f4_child':
                session.alt_f4(child)
            else:
                session.caption_close(child)
            wait(lambda: all(w.handle != closed_handle for w in session.windows()))
            session.expect_focus(main, 'child-close')
            session.expect_count(1)
            if session.process.poll() is not None:
                raise AssertionError('Closing child exited the main process')
            if case == 'reopen':
                reopened = session.open_module(main)
                handles.append(reopened.handle)
                # Root must be fresh, then the experiment must start from zero.
                session.interactive_child(reopened, 'reopened')
                session.expect_count(2)
        elif case == 'reuse':
            same = session.open_module(main, existing=True)
            if same.handle != child.handle:
                raise AssertionError('Same-module window was not reused')
            session.expect_count(2)
            session.expect_text(same, 'Counter: 1')
    return {**session.finish(main, close=case not in ('caption','alt_f4_main')), 'nativeHwnds': handles,
            'captionObservations': observations}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exe', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--iterations', type=int, default=1)
    parser.add_argument('--cases', nargs='+', choices=CASES, default=DEFAULT_CASES)
    parser.add_argument('--launch-mode', choices=['direct', 'manual-start-menu'], default='direct')
    parser.add_argument('--procdump', type=Path)
    parser.add_argument('--build-info', type=Path, help='JSON provenance: source SHA, Flutter/engine, mode, version')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    report = {'status': 'RUNNING', 'runs': [], 'screenshotsReview': 'PENDING',
              'engineDestruction': 'UNVERIFIED', 'windowIdKind': 'native HWND, not Dart controller UUID',
              'launchMode': args.launch_mode, 'platform': platform.platform(),
              'moduleRootEvidence': 'UIA module content; router URI not instrumented',
              'activationEvidence': 'user-attested-start-menu' if args.launch_mode == 'manual-start-menu' else 'direct-exe'}
    exit_code = 1
    started = datetime.now().astimezone().isoformat()
    exe = None
    try:
        if sys.platform != 'win32':
            raise Blocked('Requires Windows with an unlocked interactive desktop')
        if args.iterations < 1:
            raise ValueError('iterations must be positive')
        try:
            ctypes.windll.user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
            ctypes.windll.user32.GetForegroundWindow.restype = ctypes.c_void_p
            import pywinauto  # noqa: F401
        except ImportError as error:
            raise Blocked('Install tool/windows_acceptance_requirements.txt') from error
        exe = args.exe.resolve(strict=True)
        import win32api
        version = win32api.GetFileVersionInfo(str(exe), '\\')
        report.update(executable=str(exe), sha256=hashlib.sha256(exe.read_bytes()).hexdigest(),
                      fileVersionWords=[version['FileVersionMS'], version['FileVersionLS']],
                      buildInfo=json.loads(args.build_info.read_text(encoding='utf-8'))
                          if args.build_info else 'NOT_CAPTURED')
        for case in args.cases:
            for iteration in range(args.iterations):
                output = args.output / f'{case}-{iteration:02d}'
                output.mkdir()
                report['activeCase'] = {'case': case, 'iteration': iteration,
                                        'startedAt': datetime.now().astimezone().isoformat()}
                session = Session(exe, output, args.procdump.resolve() if args.procdump else None, args.launch_mode)
                report['activeCase']['pid'] = session.pid
                try:
                    result = run_case(session, case)
                    report['runs'].append({**report['activeCase'], **result})
                    print(f'PASS {case} {iteration + 1}/{args.iterations}', flush=True)
                finally:
                    session.cleanup()
        # Event access errors are failures, not an empty event list.
        report['events'] = crash_events(exe, started, [r['pid'] for r in report['runs']])
        if report['events']['matches']:
            raise AssertionError('Application Error 1000 recorded for tested PID/path')
        report['status'], exit_code = 'PASS', 0
        report.pop('activeCase', None)
    except Blocked as error:
        report.update(status='BLOCKED', error=str(error))
        exit_code = 2
    except Exception as error:
        report.update(status='FAIL', error=str(error), traceback=traceback.format_exc())
    finally:
        if args.launch_mode == 'manual-start-menu' and exe is not None:
            report['activationEvents'] = activation_evidence(exe, started)
        (args.output / 'result.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps({'status': report['status'], 'report': str(args.output / 'result.json')}, ensure_ascii=False))
    return exit_code


if __name__ == '__main__':
    raise SystemExit(main())
