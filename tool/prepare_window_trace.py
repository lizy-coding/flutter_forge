"""Export bounded, pseudonymized Forge window records for Trace Diagnose.

This preserves observed phases; it never manufactures lifecycle outcomes.
"""
import argparse
import json
from pathlib import Path
import sys

PREFIX = '[multi-window] '
OPERATIONS = {'window_open', 'create_window', 'reuse_window', 'startup_failed', 'show_window_failed'}
PHASES = {'started', 'succeeded', 'failed', 'timed_out'}
MODULES = {'/tree-state', '/microtask'}
CATEGORIES = {'basic', 'async', 'state', 'ui', 'popupTable', 'platform'}
MAX_LINE = 64 * 1024


def prepare(source, target, platform, capture, synthetic=False):
    identifiers = {'sessionId': {}, 'operationId': {}, 'controllerId': {}}
    stats = {'exported': 0, 'malformed': 0, 'unsupported': 0, 'oversized': 0, 'text_warnings': 0}

    def identity(value):
        return (type(value) is int or isinstance(value, str) and bool(value.strip()))

    with target.open('x', encoding='utf-8') as output, source.open('rb') as input_stream:
        while True:
            raw = input_stream.readline(MAX_LINE + 1)
            if not raw:
                break
            if len(raw) > MAX_LINE:
                stats['oversized'] += 1
                while raw and not raw.endswith(b'\n'):
                    raw = input_stream.readline(MAX_LINE + 1)
                continue
            text = raw.decode('utf-8', errors='replace')
            if PREFIX not in text:
                continue
            payload = text.split(PREFIX, 1)[1].lstrip()
            if not payload.startswith(('{', '[')):
                stats['text_warnings'] += 1
                continue
            try:
                event = json.loads(payload)
            except (ValueError, TypeError):
                stats['malformed'] += 1
                continue
            if not isinstance(event, dict) or not isinstance(event.get('operation'), str) or event['operation'] not in OPERATIONS:
                stats['unsupported'] += 1
                continue
            clean = {'operation': event['operation'], 'platform': platform,
                     'capture': capture, 'synthetic': synthetic or event.get('synthetic') is True}
            if isinstance(event.get('phase'), str) and event['phase'] in PHASES:
                clean['phase'] = event['phase']
            for field, table in identifiers.items():
                value = event.get(field)
                if not identity(value):
                    continue  # Invalid/missing correlation evidence stays invalid/missing.
                # An operation ID is scoped to its original session.
                key = (str(event.get('sessionId')), str(value)) if field == 'operationId' else str(value)
                if key not in table:
                    table[key] = f'{field}-{len(table) + 1}'
                clean[field] = table[key]
            if isinstance(event.get('modulePath'), str) and event['modulePath'] in MODULES:
                clean['modulePath'] = event['modulePath']
            if isinstance(event.get('category'), str) and event['category'] in CATEGORIES:
                clean['category'] = event['category']
            elapsed = event.get('elapsedMs')
            if type(elapsed) is int and elapsed >= 0:
                clean['elapsedMs'] = elapsed
            if event.get('errorType') == 'TimeoutException':
                clean['errorType'] = 'TimeoutException'
            if 'error' in event or 'errorType' in event:
                clean['errorPresent'] = True
            output.write(PREFIX + json.dumps(clean, ensure_ascii=False) + '\n')
            stats['exported'] += 1
    return stats


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--input', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--platform', choices=['windows', 'macos', 'linux', 'unknown'], required=True)
    parser.add_argument('--capture', choices=['flutter-run-debug-stdout', 'direct-exe-stdout', 'flutter-test-fake-platform'], required=True)
    parser.add_argument('--synthetic', action='store_true')
    args = parser.parse_args()
    if args.capture == 'flutter-test-fake-platform' and not args.synthetic:
        parser.error('Fake-platform capture requires --synthetic')
    stats = prepare(args.input, args.output, args.platform, args.capture, args.synthetic)
    print(json.dumps(stats))
    return 0 if stats['exported'] and not stats['malformed'] and not stats['oversized'] else 2


if __name__ == '__main__':
    sys.exit(main())
