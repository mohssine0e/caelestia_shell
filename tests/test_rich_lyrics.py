"""Offline provider tests using synthetic metadata and text."""

import unittest
from unittest.mock import Mock

from scripts import rich_lyrics as rich


class RichLyricsTests(unittest.TestCase):
    def setUp(self):
        self.track = rich.metadata.Track("Artist", "Example", "Record", 120)
        self.unison = {
            "song": "Example", "artist": "Artist", "duration": 120,
            "videoId": "abcdefghijk", "format": "ttml", "syncType": "richsync",
            "submitter": {"displayName": "Editor", "keyId": "test"},
            "lyrics": '<p begin="1s"><span begin="1s" end="2s">test</span></p>',
        }
        self.song = {"id": 5, "name": "Example", "ar": [{"name": "Artist"}],
                     "dt": 120000, "al": {"name": "Record"}}

    def test_unison_uses_browser_metadata_and_keeps_credit(self):
        track = rich.metadata.Track("Channel", "Artist - Example (Official Video)", "", 120)
        get = Mock(return_value={"data": self.unison})
        result = rich.lookup(track, get)
        get.assert_called_once_with(rich.UNISON, {"song": "Example", "artist": "Artist", "duration": 120})
        self.assertEqual(result["format"], "ttml")
        self.assertEqual(result["credit"], {"video": "abcdefghijk", "name": "Editor", "key": "test"})

    def test_enhanced_lrc_and_topic_channel(self):
        data = dict(self.unison, format="lrc", lyrics="[00:01.00]<00:01.00>test <00:01.20>case")
        track = rich.metadata.Track("Artist - Topic", "Example", "", 120)
        self.assertEqual(rich.lookup(track, lambda *_: {"data": data})["format"], "lrc")

    def test_netease_checks_release_before_requesting_yrc(self):
        songs = [dict(self.song, name="Example (Live)", id=1),
                 dict(self.song, dt=160000, id=2),
                 dict(self.song, ar=[{"name": "Someone"}], id=3),
                 dict(self.song, al={}, id=4), self.song]
        get = Mock(side_effect=[TimeoutError(), {"result": {"songs": songs}},
                                {"yrc": {"lyric": "[1000,1200](1000,200,0)te(1200,1000,0)st"}}])
        self.assertEqual(rich.lookup(self.track, get)["format"], "yrc")
        self.assertEqual(get.call_args.args[1]["id"], 5)

    def test_skip_wrong_versions_duration_and_line_only(self):
        for change in [{"song": "Example (Remix)"}, {"duration": 124}, {"artist": "Other"},
                       {"syncType": "linesync"}, {"lyrics": "<p>test</p>"}, {"song": "Examples"}]:
            with self.subTest(change=change):
                get = Mock(side_effect=[{"data": dict(self.unison, **change)}, {}])
                self.assertIsNone(rich.lookup(self.track, get))
                self.assertEqual(get.call_count, 2)

    def test_skip_non_music_and_missing_artist(self):
        get = Mock()
        for title in ("Podcast Episode 2", "Example"):
            rich.lookup(rich.metadata.Track("", title, "", 120), get)
        get.assert_not_called()

    def test_failures_are_optional(self):
        get = Mock(side_effect=[ValueError(), OSError()])
        self.assertIsNone(rich.lookup(self.track, get))
