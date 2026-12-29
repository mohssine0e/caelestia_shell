import json
from pathlib import Path
import tempfile
import unittest

from scripts.shell_monitor import Monitor, PAGE_KIB, SCRIPTS, TICKS


class MonitorTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.proc = Path(temp.name)
        self.monitor = Monitor(42, self.proc)
        self.stat("42", "qs", 0)
        self.stat("42/task/42", "qs", 0)
        self.stat("42/task/43", "QSGRenderThread", 0)

    def stat(self, relative, name, ticks, start=1):
        path = self.proc / relative
        path.mkdir(parents=True, exist_ok=True)
        fields = ["0"] * 22
        fields[11], fields[19], fields[21] = str(ticks), str(start), "50"
        (path / "stat").write_text(f"{path.name} ({name}) " + " ".join(fields))
        return path

    def test_first_sample_and_per_core_usage(self):
        first = self.monitor.sample(1)
        self.assertIsNone(first["cpu"])
        self.assertEqual(first["kib"], 50 * PAGE_KIB)
        self.stat("42", "qs", 3 * TICKS)
        self.stat("42/task/42", "qs", TICKS)
        self.stat("42/task/43", "QSGRenderThread", 2 * TICKS)
        sample = self.monitor.sample(3)
        self.assertEqual(sample["cpu"], 150)
        self.assertEqual(sample["lanes"], dict(ui=50, render=100, workers=0))

    def test_helpers_are_scoped_and_arguments_private(self):
        (self.proc / "42/task/43/children").write_text("51 52 53 54")
        for pid, script in [("51", SCRIPTS / "rich_lyrics.py"), ("52", SCRIPTS / "lyrics_translate.py"),
                            ("53", Path("/tmp/rich_lyrics.py"))]:
            path = self.stat(pid, "a ) b", 0)
            (path / "cmdline").write_bytes(f"python3\0{script}\0private\0".encode())
        self.monitor.sample(1)
        self.stat("51", "a ) b", TICKS)
        self.stat("52", "a ) b", 10000, start=2)
        sample = self.monitor.sample(3)
        self.assertEqual(sample["helpers"], [dict(name="Lyrics", cpu=50, kib=100 * PAGE_KIB)])
        self.assertNotIn("private", json.dumps(sample))
        (self.proc / "42/task/43/children").write_text("")
        self.assertFalse(self.monitor.sample(5)["helpers"])
