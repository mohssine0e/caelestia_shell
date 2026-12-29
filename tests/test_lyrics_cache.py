"""Tests for the private metadata-keyed lyrics cache."""

import gzip
import json
import sqlite3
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
        self.environment = patch.dict(os.environ, {"XDG_CACHE_HOME": self.temp.name, "XDG_DATA_HOME": self.temp.name})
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

    def test_syllables_round_trip(self):
        word = self.state["lines"][0]["words"][0]
        word["parts"] = [{"time": 1.25, "end": 1.3, "length": 2},
                         {"time": 1.3, "end": 1.6, "length": 3}]
        lyrics_cache.handle("put", {**self.track, "state": self.state})
        self.assertEqual(lyrics_cache.handle("get", self.track)["state"]["lines"], self.state["lines"])

    def test_aeri_album_recording_takes_priority_over_thumbnail_and_cache(self):
        root = Path(self.temp.name) / "ytm-rs"
        (root / "lyrics_cache").mkdir(parents=True)
        art = "https://i.ytimg.com/vi/VideoId1234/default.jpg"
        track = dict(self.track, aeri_art=art, duration=150)
        lyrics_cache.handle("put", dict(self.track, state=self.state, timing_scale=1.1))
        db = sqlite3.connect(root / "history.db")
        db.executescript("""
            CREATE TABLE songs(id, title, album, art, length_ms);
            CREATE TABLE song_artists(song_id, name, pos);
            INSERT INTO songs VALUES ('AlbumId1234', 'A Song', 'Album', '', 150000);
            INSERT INTO song_artists VALUES ('AlbumId1234', 'Example Artist', 0);
        """)
        db.close()
        path = root / "lyrics_cache/AlbumId1234-0.json.gz"
        self.assertEqual(lyrics_cache.handle("get", track)["state"]["source"], "LRCLIB")
        parts = [{"text": "te", "start": 1000, "dur": 200},
                 {"text": "st ", "start": 1200, "dur": 1800},
                 {"text": "other", "start": 1400, "dur": 200, "bg": True}]
        source = {"sync": "Word", "provider": "Test", "lines": [
            {"text": "test", "start": 1000, "dur": 2000, "parts": parts}]}
        entry = {"video_id": "AlbumId1234", "set": {"sources": [{"sync": "Line"}, source]}}
        path.write_bytes(gzip.compress(json.dumps(entry).encode()))
        hit = lyrics_cache.handle("get", track)
        self.assertEqual(hit["state"]["source"], "Aeri (Test)")
        self.assertEqual(hit["timing_scale"], 1)
        spans = hit["state"]["lines"][0]["spans"]
        self.assertEqual(len(spans), 2)
        self.assertEqual(spans[1], {"text": "st ", "time": 1.2, "end": 3})
        self.assertEqual(lyrics_cache.handle("get", self.track)["timing_scale"], 1.1)
        path.write_bytes(b"broken")
        self.assertEqual(lyrics_cache.handle("get", track)["state"]["source"], "LRCLIB")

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

    def test_upgrade_rechecks_runtime_and_translation_alignment(self):
        track = dict(self.track, duration=90)
        lyrics_cache.handle("put", dict(track, state=self.state))
        lyrics_cache.handle("put-translation", dict(track, language="ar", lines=["a", "b"]))
        self.assertEqual(lyrics_cache.handle("get", dict(track, duration=104))["status"], "miss")
        self.state["lines"][1]["text"] = "New"
        lyrics_cache.handle("put", dict(track, state=self.state))
        self.assertFalse(lyrics_cache.handle("get", track)["translations"])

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
