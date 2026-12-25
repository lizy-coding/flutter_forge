import csv
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, MagicMock, patch

import windows_resource_probe as probe


class ResourceProbeTest(unittest.TestCase):
    def process(self, pid, private):
        p = MagicMock(pid=pid)
        p.create_time.return_value = 123
        p.memory_info.return_value = SimpleNamespace(private=private, rss=500)
        p.num_handles.return_value = 30
        p.num_threads.return_value = 4
        p.cpu_times.return_value = SimpleNamespace(user=2, system=1)
        return p

    def test_tree_separates_private_and_working_set(self):
        root = self.process(8, 80)
        root.children.return_value = [self.process(9, 50)]
        with TemporaryDirectory() as d, patch.object(probe.time, 'sleep'), patch.object(
                probe, 'gui_reader', return_value=lambda pid: [3, 4]):
            result = probe.capture(root, 20, Path(d))
            with (Path(d) / 'samples.csv').open() as f:
                rows = list(csv.DictReader(f))
            self.assertEqual(len(rows), 40)
            self.assertEqual(rows[0]['workingSet'], '500')
            self.assertEqual(result['privateBytes']['peak'], 130)
            self.assertEqual(result['handles']['peak'], 60)
            self.assertEqual(result['gdi']['endMinusStartMedian'], 0)

    def test_pid_reuse_discards_snapshot(self):
        process = self.process(8, 100)
        process.is_running.side_effect = [True, False]
        with self.assertRaises(RuntimeError):
            probe.sample(process, Mock(return_value=[1, 2]))

    def test_short_or_empty_trace_is_not_a_baseline(self):
        with self.assertRaises(ValueError):
            probe.summarize([])
        rows = [dict.fromkeys(probe.METRICS, n) for n in range(30)]
        self.assertEqual(probe.summarize(rows)['user']['endMinusStartMedian'], 20)


if __name__ == '__main__':
    unittest.main()
