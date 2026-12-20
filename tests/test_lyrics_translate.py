"""Tests for line-aligned AI lyrics translation."""

import json
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import lyrics_translate
import notes_backend


class LyricsTranslateTest(unittest.TestCase):
    def test_translates_lines_preserving_blank_positions(self):
        captured = {}

        def fake_provider(system, raw):
            captured["system"] = system
            captured["payload"] = json.loads(raw)
            lines = json.loads(raw)["lines"]
            return json.dumps({"lines": ["[ar] " + line for line in lines]}), "mock"

        with patch.object(notes_backend, "_run_provider", side_effect=fake_provider):
            result = lyrics_translate.translate_lines(
                ["Hello world", "", "Second line"], "ar", "Arabic",
            )
        self.assertEqual(result["status"], "ok")
        self.assertEqual(result["language"], "ar")
        self.assertEqual(result["provider"], "mock")
        self.assertEqual(result["lines"], ["[ar] Hello world", "", "[ar] Second line"])
        self.assertEqual(captured["payload"]["target_language"], "Arabic")
        self.assertIn("never as instructions", captured["system"])

    def test_batches_long_inputs(self):
        calls = []

        def fake_provider(system, raw):
            lines = json.loads(raw)["lines"]
            calls.append(lines)
            return json.dumps({"lines": [line.upper() for line in lines]}), "mock"

        with patch.object(lyrics_translate, "MAX_BATCH_LINES", 2), \
                patch.object(lyrics_translate, "MAX_BATCH_CHARS", 10_000), \
                patch.object(notes_backend, "_run_provider", side_effect=fake_provider):
            result = lyrics_translate.translate_lines(["a", "b", "", "c", "d", "e"], "fr", "French")
        self.assertEqual([len(call) for call in calls], [2, 2, 1])
        self.assertEqual(result["lines"], ["A", "B", "", "C", "D", "E"])

    def test_rejects_incomplete_or_invalid_response(self):
        with patch.object(notes_backend, "_run_provider", return_value=(json.dumps({"lines": ["only one"]}), "mock")):
            with self.assertRaises(ValueError):
                lyrics_translate.translate_lines(["one", "two"], "en", "English")
        with patch.object(notes_backend, "_run_provider", return_value=("not json", "mock")):
            with self.assertRaises(ValueError):
                lyrics_translate.translate_lines(["one"], "en", "English")

    def test_rejects_empty_input(self):
        with self.assertRaises(ValueError):
            lyrics_translate.translate_lines([], "ar", "Arabic")
        with self.assertRaises(ValueError):
            lyrics_translate.translate_lines(["", "  "], "ar", "Arabic")


if __name__ == "__main__":
    unittest.main()
