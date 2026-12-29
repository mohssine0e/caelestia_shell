"""Find word-synced text using MPRIS metadata, independently of the player."""

import json
import math
import re
import sys
import urllib.parse
import urllib.request
from http.client import HTTPException

if __package__:
    from . import lrclib_lyrics as metadata
else:
    import lrclib_lyrics as metadata

UNISON = "https://unison.betterlyrics.org/lyrics"
NETEASE = "https://music.163.com"


def get_json(url, params):
    headers = {"User-Agent": metadata.USER_AGENT, "Accept": "application/json"}
    if url.startswith(NETEASE + "/"):
        headers["Referer"] = NETEASE + "/"
    req = urllib.request.Request(url + "?" + urllib.parse.urlencode(params), headers=headers)
    with urllib.request.urlopen(req, timeout=3) as response:
        raw = response.read(1_000_001)
    return json.loads(raw) if len(raw) <= 1_000_000 else {}


def query_track(track):
    if metadata.should_skip_lyrics(track.artist, track.title, track.album):
        return None
    # Browser players often identify the uploader as the artist.
    title = metadata.upload_title(track.title)
    artist = re.sub(r"\s+-\s+Topic$", "", track.artist, flags=re.I).strip()
    pair = re.split(r"\s+[–—-]\s+", title, maxsplit=1)
    if len(pair) == 2:
        left, right = pair
        if metadata.normalize(right) == metadata.normalize(artist):
            title = left
        elif not artist or metadata.normalize(left) == metadata.normalize(artist):
            artist, title = left, right
        elif not track.labels and re.search(r"official|lyrics?|video", track.title, re.I):
            artist, title = left, right
    if not artist or not title or not math.isfinite(track.duration) or track.duration < 0:
        return None
    return metadata.Track(artist, title, track.album, track.duration)


def matches(track, title, artists, seconds):
    # Don't attach timing to a remix, live take or cover with a similar name.
    if not title or metadata.version_labels(title) != track.labels:
        return False
    if metadata.normalize(metadata.clean_title(title)) != metadata.normalize(track.title):
        return False
    names = {metadata.normalize(a) for a in track.artists}
    if not any(metadata.normalize(a) in names for a in artists):
        return False
    return not track.duration or not seconds or abs(track.duration - seconds) <= 2


def unison(track, get):
    params = {"song": track.title, "artist": track.artists[0]}
    if track.duration:
        params["duration"] = round(track.duration)
    data = get(UNISON, params).get("data") or {}
    if data.get("syncType") != "richsync" or data.get("format") not in ("ttml", "lrc"):
        return None
    if not matches(track, data.get("song"), metadata.split_artists(data.get("artist") or ""),
                   float(data.get("duration") or 0)):
        return None
    text = data.get("lyrics")
    if not isinstance(text, str) or not re.search(r"<(?:span\b[^>]*\bbegin\s*=|\d+:\d+)", text, re.I):
        return None
    sub = data.get("submitter") or {}
    video = data.get("videoId") or ""
    if not re.fullmatch(r"[A-Za-z0-9_-]{11}", video):
        return None
    credit = {"video": video, "name": str(sub.get("displayName") or "")[:100],
              "key": str(sub.get("keyId") or "")[:128]}
    return {"format": data["format"], "text": text, "credit": credit}


def netease(track, get):
    result = get(NETEASE + "/api/cloudsearch/pc",
                 {"s": track.title + " " + track.artists[0], "type": 1, "limit": 10})
    choices = []
    for song in (result.get("result") or {}).get("songs") or []:
        artists = [a["name"] for a in song.get("ar", []) if a.get("name")]
        seconds = float(song.get("dt") or 0) / 1000
        if seconds > 0 and matches(track, song.get("name"), artists, seconds):
            album = (song.get("al") or {}).get("name")
            choices.append((album != track.album, abs(track.duration - seconds), int(song["id"])))
    # Another release of the same recording may have richer timing.
    for _, _, song_id in sorted(choices)[:2]:
        response = get(NETEASE + "/api/song/lyric/v1", {"id": song_id, "lv": -1, "yv": -1})
        text = (response.get("yrc") or {}).get("lyric")
        if isinstance(text, str) and re.search(r"\(\d+,\d+,-?\d+\)", text):
            return {"format": "yrc", "text": text}
    return None


def lookup(track, get=get_json):
    track = query_track(track)
    if not track or not track.artists:
        return None
    for provider in (unison, netease):
        try:
            candidate = provider(track, get)
            if candidate:
                return candidate
        except (OSError, HTTPException, ValueError, KeyError, TypeError, AttributeError, OverflowError):
            continue
    return None


if __name__ == "__main__":
    track = json.load(sys.stdin)
    result = lookup(metadata.Track(track["artist"], track["title"], track["album"], track["duration"]))
    print(json.dumps(result or {}, ensure_ascii=False))
