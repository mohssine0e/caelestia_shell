import json
import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

from memory_test_support import TempConfig  # noqa: F401  (sets sys.path)

import store_guard


class StoreGuardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.dir = Path(self.temp.name)

    def test_missing_store_reports_missing(self):
        self.assertEqual(store_guard.backup(str(self.dir / "missing.json")), {"status": "missing"})

    def test_corrupt_store_is_copied_with_private_mode(self):
        path = self.dir / "tasks.json"
        path.write_bytes(b"{not valid json")
        result = store_guard.backup(str(path))
        self.assertEqual(result["status"], "corrupt")
        backup = Path(result["backup_path"])
        self.assertTrue(backup.exists())
        self.assertEqual(backup.read_bytes(), b"{not valid json")
        self.assertEqual(stat.S_IMODE(backup.stat().st_mode), 0o600)
        self.assertEqual(path.read_bytes(), b"{not valid json")

    def test_cli_prints_json(self):
        path = self.dir / "notes.json"
        path.write_text("broken", encoding="utf-8")
        script = Path(__file__).resolve().parents[1] / "scripts" / "store_guard.py"
        out = subprocess.run(["python3", str(script), str(path)], capture_output=True, text=True, check=True)
        result = json.loads(out.stdout)
        self.assertEqual(result["status"], "corrupt")
        self.assertTrue(os.path.exists(result["backup_path"]))


if __name__ == "__main__":
    unittest.main()
