"""Read-only Windows sampling. No application launch, injection or termination."""
import argparse
import csv
import ctypes
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
from statistics import median
import sys
import time

METRICS = ('privateBytes', 'handles', 'threads', 'gdi', 'user')
FIELDS = ('elapsed', 'utc', 'pid', 'created', *METRICS, 'workingSet', 'cpuSeconds')


def sample(process, gui_counts):
    if not process.is_running():
        raise RuntimeError('Process exited or PID reused')
    with process.oneshot():
        memory = process.memory_info()
        cpu = process.cpu_times()
        gdi, user = gui_counts(process.pid)
        result = dict(pid=process.pid, created=process.create_time(),
                      privateBytes=memory.private, workingSet=memory.rss,
                      handles=process.num_handles(), threads=process.num_threads(),
                      gdi=gdi, user=user, cpuSeconds=cpu.user + cpu.system)
    if not process.is_running():
        raise RuntimeError('Process changed during snapshot')
    return result


def gui_reader():
    from ctypes import wintypes
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    user = ctypes.WinDLL('user32', use_last_error=True)
    kernel.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    kernel.OpenProcess.restype = wintypes.HANDLE
    kernel.CloseHandle.argtypes = (wintypes.HANDLE,)
    user.GetGuiResources.argtypes = (wintypes.HANDLE, wintypes.DWORD)
    user.GetGuiResources.restype = wintypes.DWORD

    def counts(pid):
        handle = kernel.OpenProcess(0x0400, False, pid)  # PROCESS_QUERY_INFORMATION
        if not handle:
            raise ctypes.WinError(ctypes.get_last_error())
        try:
            values = []
            for kind in (0, 1):
                ctypes.set_last_error(0)
                value = user.GetGuiResources(handle, kind)
                if not value and ctypes.get_last_error():
                    raise ctypes.WinError(ctypes.get_last_error())
                values.append(value)
            return values
        finally:
            kernel.CloseHandle(handle)
    return counts


def summarize(totals):
    if len(totals) < 20:
        raise ValueError('Need at least 20 complete process-tree samples')
    return {key: dict(peak=max(row[key] for row in totals),
                      endMinusStartMedian=median(row[key] for row in totals[-10:]) -
                      median(row[key] for row in totals[:10])) for key in METRICS}


def capture(root, seconds, directory):
    counts = gui_reader()
    totals = []
    start = time.monotonic()
    with (directory / 'samples.csv').open('x', newline='', encoding='utf-8') as out:
        writer = csv.DictWriter(out, fieldnames=FIELDS)
        writer.writeheader()
        for tick in range(seconds):
            time.sleep(max(0, start + tick - time.monotonic()))
            elapsed = round(time.monotonic() - start, 3)
            stamp = datetime.now(timezone.utc).isoformat()
            rows = [sample(p, counts) for p in [root, *root.children(recursive=True)]]
            for row in rows:
                writer.writerow(dict(elapsed=elapsed, utc=stamp, **row))
            out.flush()
            totals.append({k: sum(row[k] for row in rows) for k in METRICS})
    return summarize(totals)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pid', required=True, type=int)
    parser.add_argument('--exe', required=True, type=Path)
    parser.add_argument('--seconds', type=int, default=1800)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    if not 20 <= args.seconds <= 7200 or args.pid < 1:
        parser.error('Expected positive PID and 20..7200 seconds')
    args.output.mkdir(parents=True, exist_ok=False)
    report = dict(status='BLOCKED', pid=args.pid, seconds=args.seconds)
    try:
        if sys.platform != 'win32':
            raise RuntimeError('Windows host required')
        import psutil
        root = psutil.Process(args.pid)
        if not args.exe.samefile(root.exe()):
            raise ValueError('PID does not match --exe')
        report.update(created=root.create_time(), exeSha256=hashlib.sha256(
            args.exe.read_bytes()).hexdigest(), status='INCOMPLETE')
        report['treeTotals'] = capture(root, args.seconds, args.output)
        report['status'] = 'CAPTURED'
    except Exception as exc:
        report['error'] = str(exc)
    finally:
        (args.output / 'summary.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(report['status'], args.output)
    return {'CAPTURED': 0, 'BLOCKED': 2, 'INCOMPLETE': 1}[report['status']]


if __name__ == '__main__':
    sys.exit(main())
