import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from prepare_window_trace import PREFIX, MAX_LINE, prepare, main


class PrepareWindowTraceTest(unittest.TestCase):
    def export(self, text):
        with tempfile.TemporaryDirectory() as directory:
            source, target = Path(directory) / 'raw.log', Path(directory) / 'export.log'
            source.write_text(text, encoding='utf-8')
            stats = prepare(source, target, 'macos', 'flutter-test-fake-platform', True)
            return stats, [json.loads(line[len(PREFIX):]) for line in target.read_text().splitlines()]

    def test_correlation_preserved_without_exporting_raw_ids_or_errors(self):
        events = [dict(operation='window_open', sessionId='private-session', operationId='private-operation',
                       modulePath='/tree-state', phase=phase, elapsedMs=number,
                       error='secret user path', stackTrace='private stack')
                  for number, phase in enumerate(['started', 'failed'])]
        stats, rows = self.export(''.join('flutter: ' + PREFIX + json.dumps(event) + '\n' for event in events))
        self.assertEqual(stats['exported'], 2)
        self.assertEqual(rows[0]['sessionId'], rows[1]['sessionId'])
        self.assertEqual(rows[0]['operationId'], rows[1]['operationId'])
        self.assertEqual(rows[1]['phase'], 'failed')
        self.assertNotIn('private', json.dumps(rows))
        self.assertNotIn('secret', json.dumps(rows))
        self.assertTrue(rows[0]['synthetic'])

    def test_same_operation_id_in_different_sessions_does_not_collide(self):
        _, rows = self.export(''.join(PREFIX + json.dumps(dict(operation='window_open',
            sessionId=session, operationId='open-1', phase='started')) + '\n' for session in ['a', 'b']))
        self.assertNotEqual(rows[0]['operationId'], rows[1]['operationId'])

    def test_missing_ids_and_terminal_are_not_invented(self):
        _, rows = self.export(PREFIX + '{"operation":"window_open","phase":"started","sessionId":false}\n')
        self.assertNotIn('sessionId', rows[0])
        self.assertNotIn('operationId', rows[0])
        self.assertEqual(len(rows), 1)

    def test_malformed_and_non_json_warnings_do_not_become_events(self):
        stats, rows = self.export(PREFIX + '{invalid\n' + PREFIX + '[]\n' + PREFIX + 'legacy warning\n')
        self.assertEqual(rows, [])
        self.assertEqual(stats['malformed'], 1)
        self.assertEqual(stats['unsupported'], 1)
        self.assertEqual(stats['text_warnings'], 1)

    def test_oversized_line_is_drained_before_next_record(self):
        stats, rows = self.export('x' * (MAX_LINE * 2) + '\n' + PREFIX + '{"operation":"reuse_window"}\n')
        self.assertEqual(stats['oversized'], 1)
        self.assertEqual(len(rows), 1)

    def test_unknown_paths_and_free_form_fields_are_not_exported(self):
        _, rows = self.export(PREFIX + '{"operation":"create_window","modulePath":"/private/user",'
                             '"category":"secret","elapsedMs":true,"errorType":"private-type"}\n')
        self.assertNotIn('modulePath', rows[0])
        self.assertNotIn('category', rows[0])
        self.assertNotIn('elapsedMs', rows[0])
        self.assertNotIn('errorType', rows[0])

    def test_untrusted_json_values_cannot_crash_membership_checks(self):
        stats, rows = self.export(PREFIX + '{"operation":[]}\n' + PREFIX +
            '{"operation":"window_open","phase":[],"category":{},"modulePath":[]}\n')
        self.assertEqual(stats['unsupported'], 1)
        self.assertEqual(len(rows), 1)
        self.assertNotIn('phase', rows[0])

    def test_existing_output_is_preserved(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / 'existing.log'
            target.write_text('keep')
            with self.assertRaises(FileExistsError):
                prepare(target, target, 'macos', 'direct-exe-stdout')
            self.assertEqual(target.read_text(), 'keep')

    def test_fake_capture_requires_explicit_synthetic_flag(self):
        with patch('sys.argv', ['prepare', '--input', 'a', '--output', 'b', '--platform', 'macos',
                               '--capture', 'flutter-test-fake-platform']), patch('sys.stderr', io.StringIO()):
            with self.assertRaises(SystemExit) as exit:
                main()
            self.assertEqual(exit.exception.code, 2)


if __name__ == '__main__':
    unittest.main()
