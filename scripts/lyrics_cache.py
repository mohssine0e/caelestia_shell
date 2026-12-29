#!/usr/bin/env python3
"""Private metadata-keyed cache for fetched lyrics and per-track timing scale."""

from __future__ import annotations

import hashlib
import json
import math
import os
import re
import sys
import tempfile
import unicodedata
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

CACHE_VERSION = 2
MAX_WORD_TEXT = 200
MAX_CACHE_BYTES = 512_000
MAX_LINES = 4000


def _normalize(value: Any) -> str:
    text = unicodedata.normalize("NFKC", str(value or "")).casefold()
    return " ".join(re.sub(r"[^\w\s]", " ", text).split())


def _path(payload: dict[str, Any]) -> Path:
    identity = "\0".join(_normalize(payload.get(key)) for key in ("artist", "title", "album"))
    if payload.get("aeri_key"):
        identity += "\0aeri:" + payload["aeri_key"]
    if not _normalize(payload.get("title")):
        raise ValueError("A track title is required.")
    digest = hashlib.sha256(identity.encode("utf-8")).hexdigest()
    cache_home = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")).expanduser()
    return cache_home / "caelestia" / "lyrics" / "metadata" / f"{digest}.json"


def _read(path: Path) -> dict[str, Any]:
    try:
        if path.stat().st_size > MAX_CACHE_BYTES:
            return {}
        value = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(value, dict) and value.get("version") == CACHE_VERSION:
            return value
    except (OSError, ValueError, json.JSONDecodeError):
        pass
    return {}


def _write(path: Path, value: dict[str, Any]) -> None:
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    raw = json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    if len(raw) > MAX_CACHE_BYTES:
        raise ValueError("Lyrics cache entry is too large.")
    fd, temporary = tempfile.mkstemp(prefix=".lyrics-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(raw)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def _scale(value: Any) -> float:
    try:
        scale = float(value)
    except (TypeError, ValueError):
        return 1.0
    return min(1.5, max(0.65, scale)) if math.isfinite(scale) else 1.0


def _clean_translations(value: Any) -> dict[str, dict[str, Any]]:
    if not isinstance(value, dict):
        return {}
    result: dict[str, dict[str, Any]] = {}
    for language, entry in value.items():
        if not isinstance(language, str) or not re.fullmatch(r"[A-Za-z]{2,8}(?:-[A-Za-z0-9]{2,8})*", language):
            continue
        if not isinstance(entry, dict):
            continue
        lines = entry.get("lines")
        if not isinstance(lines, list) or not 0 < len(lines) <= MAX_LINES:
            continue
        clean_lines: list[str] = []
        valid = True
        for line in lines:
            if not isinstance(line, str) or len(line) > 5000:
                valid = False
                break
            clean_lines.append(line)
        if not valid or not any(line.strip() for line in clean_lines):
            continue
        result[language.lower()] = {
            "lines": clean_lines,
            "updated_at": str(entry.get("updated_at") or ""),
        }
    return result


def _clean_state(value: Any) -> dict[str, Any] | None:
    if not isinstance(value, dict) or value.get("status") not in {"synced", "plain", "instrumental"}:
        return None
    status = value["status"]
    result: dict[str, Any] = {
        "status": status,
        "source": str(value.get("source") or "")[:120],
        "approximate": bool(value.get("approximate")),
        "match": value.get("match") if isinstance(value.get("match"), dict) else None,
    }
    if status == "synced":
        lines = value.get("lines")
        if not isinstance(lines, list) or not 0 < len(lines) <= MAX_LINES:
            return None
        clean_lines = []
        for line in lines:
            if not isinstance(line, dict):
                return None
            try:
                timestamp = float(line.get("time"))
            except (TypeError, ValueError):
                return None
            text = str(line.get("text") or "")
            if not math.isfinite(timestamp) or timestamp < 0 or len(text) > 5000:
                return None
            clean_line: dict[str, Any] = {"time": timestamp, "text": text}
            words = line.get("words")
            if isinstance(words, list) and words:
                clean_words = []
                for word in words:
                    if not isinstance(word, dict):
                        continue
                    try:
                        word_time = float(word.get("time"))
                    except (TypeError, ValueError):
                        continue
                    word_text = str(word.get("text") or "")
                    if not math.isfinite(word_time) or word_time < 0 or not word_text.strip() or len(word_text) > MAX_WORD_TEXT:
                        continue
                    clean_word: dict[str, Any] = {"time": word_time, "text": word_text}
                    try:
                        word_end = float(word.get("end"))
                    except (TypeError, ValueError):
                        word_end = None
                    if word_end is not None and math.isfinite(word_end) and word_end > word_time:
                        clean_word["end"] = word_end
                        parts = word.get("parts")
                        if isinstance(parts, list) and 1 < len(parts) <= MAX_WORD_TEXT:
                            cleaned = []
                            previous = word_time
                            for part in parts:
                                try:
                                    start, end = float(part["time"]), float(part["end"])
                                    length = int(part["length"])
                                except (KeyError, TypeError, ValueError, OverflowError):
                                    break
                                if not (previous <= start < end <= word_end and 0 < length <= 2 * MAX_WORD_TEXT):
                                    break
                                cleaned.append({"time": start, "end": end, "length": length})
                                previous = end
                            if len(cleaned) == len(parts):
                                clean_word["parts"] = cleaned
                    clean_words.append(clean_word)
                if clean_words:
                    clean_line["words"] = clean_words
            clean_lines.append(clean_line)
        result["lines"] = clean_lines
        result["plain"] = ""
    elif status == "plain":
        plain = str(value.get("plain") or "")
        if not plain or len(plain) > 100_000:
            return None
        result["lines"] = []
        result["plain"] = plain
    else:
        result["lines"] = []
        result["plain"] = ""
    return result


def handle(action: str, payload: dict[str, Any]) -> dict[str, Any]:
    local = None
    if action == "get" and "aeri_art" in payload:
        if __package__:
            from .aeri_timing import lookup
        else:
            from aeri_timing import lookup
        local = lookup(payload)
        if local:
            # Keep translations and speed settings tied to this exact line set.
            payload = {**payload, "aeri_key": local["aeri_key"]}
    path = _path(payload)
    record = _read(path)
    if action == "get":
        # Older records have no duration. Let the provider check their timing
        # quality, but never reuse a known different cut of the same song.
        if record.get("duration") and payload.get("duration"):
            if abs(float(record["duration"]) - float(payload["duration"])) > 2:
                record = {}
        state = local or _clean_state(record.get("state"))
        translations = _clean_translations(record.get("translations"))
        if state is None and not translations and not record:
            return {"status": "miss", "timing_scale": 1.0, "translations": {}}
        return {
            "status": "hit" if state is not None else "miss",
            "state": state,
            "translations": translations,
            "timing_scale": _scale(record.get("timing_scale", 1.0)),
            "scale_locked": bool(record.get("scale_locked", False)),
        }
    if action == "put":
        state = _clean_state(payload.get("state"))
        if state is None:
            raise ValueError("Only valid lyric results can be cached.")
        translations = _clean_translations(record.get("translations"))
        old = _clean_state(record.get("state"))
        if old and (old.get("plain") != state.get("plain") or
                    [line["text"] for line in old["lines"]] != [line["text"] for line in state["lines"]]):
            translations = {}
        record = {
            "version": CACHE_VERSION,
            "duration": payload.get("duration", 0),
            "artist": str(payload.get("artist") or "")[:300],
            "title": str(payload.get("title") or "")[:500],
            "album": str(payload.get("album") or "")[:300],
            "state": state,
            "translations": translations,
            "timing_scale": _scale(payload.get("timing_scale", 1.0)),
            "scale_locked": bool(payload.get("scale_locked", record.get("scale_locked", False))),
            "updated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        }
        _write(path, record)
        return {"status": "saved"}
    if action == "put-translation":
        language = str(payload.get("language") or "").strip().lower()
        if not re.fullmatch(r"[a-z]{2,8}(?:-[a-z0-9]{2,8})*", language):
            raise ValueError("Invalid translation language.")
        lines = payload.get("lines")
        if not isinstance(lines, list) or not 0 < len(lines) <= MAX_LINES:
            raise ValueError("Only valid translations can be cached.")
        clean_lines: list[str] = []
        for line in lines:
            if not isinstance(line, str) or len(line) > 5000:
                raise ValueError("Only valid translations can be cached.")
            clean_lines.append(line)
        if not any(line.strip() for line in clean_lines):
            raise ValueError("Only valid translations can be cached.")
        record = record or {
            "version": CACHE_VERSION,
            "artist": str(payload.get("artist") or "")[:300],
            "title": str(payload.get("title") or "")[:500],
            "album": str(payload.get("album") or "")[:300],
            "state": None,
        }
        translations = _clean_translations(record.get("translations"))
        translations[language] = {
            "lines": clean_lines,
            "updated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        }
        record["translations"] = translations
        record["updated_at"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
        _write(path, record)
        return {"status": "saved", "language": language}
    if action == "scale":
        record = record or {
            "version": CACHE_VERSION,
            "artist": str(payload.get("artist") or "")[:300],
            "title": str(payload.get("title") or "")[:500],
            "album": str(payload.get("album") or "")[:300],
            "state": None,
        }
        record["timing_scale"] = _scale(payload.get("timing_scale"))
        record["scale_locked"] = True
        record["updated_at"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
        _write(path, record)
        return {"status": "saved", "timing_scale": record["timing_scale"]}
    raise ValueError("Unknown lyrics cache action.")


def main() -> int:
    try:
        payload = json.load(sys.stdin)
        if not isinstance(payload, dict):
            raise ValueError("Expected a JSON object.")
        print(json.dumps(handle(sys.argv[1] if len(sys.argv) > 1 else "", payload), ensure_ascii=False))
        return 0
    except Exception as error:
        print(json.dumps({"status": "error", "message": str(error)}, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
