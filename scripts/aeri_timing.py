"""Read word timings for the current Aeri track from its local lyrics cache."""

import gzip
import json
import os
import re
import sqlite3
import zlib
from contextlib import closing
from pathlib import Path

_VIDEO_ID = re.compile(r"[\w-]{11}", re.ASCII)
_YT_ART = re.compile(r"^https?://(?:[\w-]+\.)*ytimg\.com/vi(?:_webp)?/([\w-]{11})/", re.ASCII)


def _song_id(root, track):
    art = track["aeri_art"]
    match = _YT_ART.match(art)
    # Aeri can show a video thumbnail while playing the album recording.
    # Prefer a unique album + runtime match over the thumbnail's video id.
    video = match[1] if match else None
    if not (root / "history.db").is_file():
        return video
    uri = (root / "history.db").as_uri() + "?mode=ro"
    duration = float(track.get("duration") or 0) * 1000
    with closing(sqlite3.connect(uri, uri=True, timeout=0.15)) as db:
        recordings, covers = [], []
        for song, album, cover, length in db.execute(
            "SELECT id, album, art, length_ms FROM songs WHERE title = ?", (track["title"],)
        ):
            if duration and length and abs(duration - length) > 2000:
                continue
            artists = [row[0] for row in db.execute(
                "SELECT name FROM song_artists WHERE song_id = ? ORDER BY pos", (song,)
            )]
            if artists and track.get("artist") in (", ".join(artists), artists[0]):
                if duration and length and album and album == track.get("album"):
                    recordings.append(song)
                if art and cover == art:
                    covers.append(song)
        if len(recordings) == 1:
            return recordings[0]
        if len(covers) == 1:
            return covers[0]
        return video if not recordings else None


def _lines(source):
    lines = []
    for line in source["lines"]:
        start = line["start"]
        spans = []
        if not line.get("instrumental"):
            for part in line.get("parts") or []:
                if part.get("bg") or not part["text"]:
                    continue
                # Spaces define word boundaries, including across timed syllables.
                spans.append({"text": part["text"], "time": part["start"] / 1000,
                              "end": (part["start"] + part["dur"]) / 1000})
        text = "" if line.get("instrumental") else line["text"].strip()
        if spans:
            text = "".join(span["text"] for span in spans).strip()
        lines.append({"time": start / 1000, "end": (start + line["dur"]) / 1000,
                      "text": text, "spans": spans})
    return lines


def lookup(track):
    root = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "ytm-rs"
    try:
        song = _song_id(root, track)
    except (sqlite3.Error, KeyError, ValueError, TypeError, OSError):
        return None
    if not song or not _VIDEO_ID.fullmatch(song):
        return None
    for variant in (0, 1):
        path = root / "lyrics_cache" / f"{song}-{variant}.json.gz"
        try:
            with gzip.open(path, "rb") as stream:
                entry = json.loads(stream.read(2_000_000))
            if entry["video_id"] != song:
                continue
            for source in entry["set"]["sources"]:
                if source["sync"] != "Word":
                    continue
                lines = _lines(source)
                if any(s["end"] > s["time"] and s["text"].strip()
                       for line in lines for s in line["spans"]):
                    provider = source["provider"]
                    return {"status": "synced", "source": f"Aeri ({provider})",
                            "aeri_key": f"{song}/{provider}", "lines": lines}
        except (OSError, EOFError, zlib.error, KeyError, ValueError, TypeError, AttributeError, OverflowError):
            continue
    return None
