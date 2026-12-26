"""Tests for the private metadata-keyed lyrics cache."""

import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import lyrics_cache


class LyricsCacheTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.environment = patch.dict(os.environ, {"XDG_CACHE_HOME": self.temp.name})
        self.environment.start()
        self.addCleanup(self.environment.stop)
        self.track = {"artist": "Example Artist", "title": "A Song", "album": "Album"}
        self.state = {
            "status": "synced",
            "source": "LRCLIB",
            "approximate": True,
            "match": {"duration": 200},
            "lines": [
                {"time": 1.25, "text": "First", "words": [{"time": 1.25, "end": 1.6, "text": "First"}]},
                {"time": 3.5, "text": "Second"},
            ],
        }

    def test_round_trip_metadata_cache(self):
        self.assertEqual(lyrics_cache.handle("get", self.track)["status"], "miss")
        lyrics_cache.handle("put", {**self.track, "state": self.state, "timing_scale": 1.25})
        hit = lyrics_cache.handle("get", {**self.track, "title": "  A SONG  "})
        self.assertEqual(hit["status"], "hit")
        self.assertEqual(hit["state"]["lines"], self.state["lines"])
        self.assertEqual(hit["timing_scale"], 1.25)
        self.assertFalse(hit["scale_locked"])

    def test_scale_setting_preserves_cached_lyrics(self):
        lyrics_cache.handle("put", {**self.track, "state": self.state, "timing_scale": 1.0})
        lyrics_cache.handle("scale", {**self.track, "timing_scale": 0.8})
        hit = lyrics_cache.handle("get", self.track)
        self.assertEqual(hit["state"]["status"], "synced")
        self.assertEqual(hit["timing_scale"], 0.8)
        self.assertTrue(hit["scale_locked"])

    def test_plain_lyrics_are_cached_without_timing(self):
        state = {"status": "plain", "plain": "one\ntwo", "source": "LRCLIB"}
        lyrics_cache.handle("put", {**self.track, "state": state})
        hit = lyrics_cache.handle("get", self.track)
        self.assertEqual(hit["status"], "hit")
        self.assertEqual(hit["state"]["lines"], [])
        self.assertEqual(hit["state"]["plain"], "one\ntwo")

    def test_old_cache_version_is_ignored(self):
        lyrics_cache.handle("put", {**self.track, "state": self.state})
        cache_file = next(Path(self.temp.name).rglob("*.json"))
        record = json.loads(cache_file.read_text())
        record["version"] = 1
        cache_file.write_text(json.dumps(record))
        self.assertEqual(lyrics_cache.handle("get", self.track)["status"], "miss")

    def test_invalid_word_timing_is_dropped_but_line_is_kept(self):
        state = {
            "status": "synced",
            "source": "Better Lyrics",
            "lines": [{"time": 2, "text": "Hi", "words": [
                {"time": "bad", "text": "Hi"},
                {"time": 2, "end": 2.5, "text": "Hi"},
                {"time": 2.5, "text": "x" * 300},
            ]}],
        }
        lyrics_cache.handle("put", {**self.track, "state": state})
        hit = lyrics_cache.handle("get", self.track)
        self.assertEqual(hit["status"], "hit")
        self.assertEqual(hit["state"]["lines"][0]["words"], [{"time": 2.0, "text": "Hi", "end": 2.5}])

    def test_cache_files_are_private(self):
        lyrics_cache.handle("put", {**self.track, "state": self.state})
        cache_file = next(Path(self.temp.name).rglob("*.json"))
        self.assertEqual(cache_file.stat().st_mode & 0o777, 0o600)
        self.assertEqual(cache_file.parent.stat().st_mode & 0o777, 0o700)

    def test_invalid_result_is_not_cached(self):
        with self.assertRaises(ValueError):
            lyrics_cache.handle("put", {**self.track, "state": {"status": "none"}})
        self.assertEqual(lyrics_cache.handle("get", self.track)["status"], "miss")

    def test_translations_round_trip_and_preserve_lyrics(self):
        lyrics_cache.handle("put", {**self.track, "state": self.state})
        saved = lyrics_cache.handle("put-translation", {
            **self.track, "language": "ar", "lines": ["الأول", "", "الثاني"],
        })
        self.assertEqual(saved["language"], "ar")
        hit = lyrics_cache.handle("get", self.track)
        self.assertEqual(hit["status"], "hit")
        self.assertEqual(hit["translations"]["ar"]["lines"], ["الأول", "", "الثاني"])
        # Re-saving lyrics must not drop cached translations.
        lyrics_cache.handle("put", {**self.track, "state": self.state, "timing_scale": 1.1})
        hit = lyrics_cache.handle("get", self.track)
        self.assertEqual(hit["translations"]["ar"]["lines"], ["الأول", "", "الثاني"])
        self.assertEqual(hit["timing_scale"], 1.1)

    def test_translation_validation(self):
        with self.assertRaises(ValueError):
            lyrics_cache.handle("put-translation", {**self.track, "language": "ar", "lines": []})
        with self.assertRaises(ValueError):
            lyrics_cache.handle("put-translation", {**self.track, "language": "bad lang", "lines": ["x"]})
        with self.assertRaises(ValueError):
            lyrics_cache.handle("put-translation", {**self.track, "language": "ar", "lines": ["", " "]})
        lyrics_cache.handle("put-translation", {**self.track, "language": "EN", "lines": ["Hello"]})
        hit = lyrics_cache.handle("get", self.track)
        self.assertEqual(hit["translations"]["en"]["lines"], ["Hello"])


if __name__ == "__main__":
    unittest.main()
