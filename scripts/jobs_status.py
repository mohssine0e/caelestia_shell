#!/usr/bin/env python3
"""Collect AgentRouter check-in state and systemd user-timer status as JSON.

Read by the Caelestia shell's Jobs dashboard tab. Read-only and fast: it never
launches Playwright; checkin.js writes state.json/credits_cache.json and this
script just reports them plus `systemctl --user` timer state.
"""

import json
import os
import subprocess
import sys
from datetime import datetime, timedelta, timezone

DIR = os.path.expanduser("~/agentrouter-checkin")
STATE_FILE = os.path.join(DIR, "state.json")
CACHE_FILE = os.path.join(DIR, "credits_cache.json")
LAST_SUCCESS_FILE = os.path.join(DIR, "last_success.txt")
LOG_FILE = os.path.join(DIR, "checkin.log")

BJ = timezone(timedelta(hours=8))
UTC = timezone.utc

FAILURE_OUTCOMES = {
    "logout_failed",
    "session_expired",
    "credit_not_confirmed",
    "error",
}


def beijing_day(dt=None):
    dt = dt or datetime.now(UTC)
    return dt.astimezone(BJ).date().isoformat()


def read_json(path, default=None):
    try:
        with open(path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else default
    except Exception:
        return default


def read_trim(path):
    try:
        with open(path, "r", encoding="utf-8") as fh:
            return fh.read().strip()
    except Exception:
        return ""


def run(cmd, timeout=5):
    try:
        res = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return res.stdout
    except Exception:
        return ""


def systemd_show(unit, props):
    out = run(["systemctl", "--user", "show", unit, "--no-pager", "-p", ",".join(props)])
    data = {}
    for line in out.splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            data[k] = v
    return data


def iso_from_usec(value):
    try:
        usec = int(value)
    except (TypeError, ValueError):
        return None
    if usec <= 0:
        return None
    return datetime.fromtimestamp(usec / 1_000_000, UTC).isoformat()


def timers_status():
    raw = run(["systemctl", "--user", "list-timers", "--all", "--output=json", "--no-pager"])
    try:
        listed = json.loads(raw) if raw.strip() else []
    except Exception:
        listed = []

    labels = {
        "agentrouter-checkin.timer": "AgentRouter check-in",
        "caelestia-gcal.timer": "Google Calendar sync",
    }

    timers = []
    for item in listed:
        unit = item.get("unit", "")
        activates = item.get("activates", "")
        next_us = item.get("next")
        last_us = item.get("last")
        svc = systemd_show(
            activates,
            [
                "Description",
                "ActiveState",
                "SubState",
                "Result",
                "ExecMainStatus",
                "ExecMainExitTimestamp",
                "ExecMainStartTimestamp",
            ],
        )
        next_iso = iso_from_usec(next_us)
        last_iso = iso_from_usec(last_us)
        now = datetime.now(UTC)
        next_dt = datetime.fromtimestamp(int(next_us) / 1_000_000, UTC) if next_us and int(next_us) > 0 else None
        left_seconds = round((next_dt - now).total_seconds()) if next_dt else None
        timers.append(
            {
                "unit": unit,
                "activates": activates,
                "label": labels.get(unit, unit.replace(".timer", "")),
                "description": svc.get("Description", ""),
                "next_us": next_us,
                "next_iso": next_iso,
                "left_seconds": left_seconds,
                "last_us": last_us,
                "last_iso": last_iso,
                "active_state": svc.get("ActiveState", ""),
                "sub_state": svc.get("SubState", ""),
                "result": svc.get("Result", ""),
                "exit_status": svc.get("ExecMainStatus", ""),
                "exit_timestamp": svc.get("ExecMainExitTimestamp", ""),
                "start_timestamp": svc.get("ExecMainStartTimestamp", ""),
            }
        )
    timers.sort(key=lambda t: (t.get("next_us") or 1 << 62))
    return timers


def agentrouter_status():
    state = read_json(STATE_FILE, {}) or {}
    cache = read_json(CACHE_FILE, {}) or {}
    history = state.get("history") if isinstance(state.get("history"), dict) else {}
    last_run = state.get("last_run") if isinstance(state.get("last_run"), dict) else None
    last_success = read_trim(LAST_SUCCESS_FILE) or state.get("last_success_day")

    now = datetime.now(UTC)
    today = beijing_day(now)
    # Next Beijing midnight reset (16:00 UTC).
    today_bj = now.astimezone(BJ).date()
    reset_dt = datetime(today_bj.year, today_bj.month, today_bj.day, tzinfo=BJ) + timedelta(days=1)
    reset_utc = reset_dt.astimezone(UTC)

    cache_claimed = set(cache.get("claimed_days") or [])
    cache_claimed_today = bool(cache.get("claimed_today"))

    def day_record(day):
        entry = history.get(day) if isinstance(history.get(day), dict) else {}
        if entry.get("confirmed"):
            return entry
        if day in cache_claimed or last_success == day:
            return {
                "beijing_day": day,
                "outcome": entry.get("outcome") or "claimed",
                "confirmed": True,
                "credit_at": entry.get("credit_at"),
                "amount": entry.get("amount", 25),
                "balance": entry.get("balance"),
            }
        return entry

    today_entry = day_record(today)
    claimed_today = bool(today_entry.get("confirmed")) or cache_claimed_today

    # Last confirmed credit across state + site cache.
    last_credit = None
    candidates = []
    for day, entry in history.items():
        if isinstance(entry, dict) and entry.get("confirmed"):
            candidates.append(entry)
    for day in cache_claimed:
        if last_success == day and not any(c.get("beijing_day") == day for c in candidates):
            candidates.append(day_record(day))
    if candidates:
        last_credit = sorted(
            candidates,
            key=lambda e: (e.get("credit_at") or "", e.get("beijing_day") or ""),
        )[-1]

    # 14-day strip, oldest -> today.
    strip = []
    today_date = now.astimezone(BJ).date()
    for i in range(13, -1, -1):
        day = (today_date - timedelta(days=i)).isoformat()
        entry = day_record(day)
        confirmed = bool(entry.get("confirmed"))
        outcome = entry.get("outcome")
        if confirmed:
            outcome = outcome or "claimed"
        elif day == today:
            outcome = outcome if outcome in FAILURE_OUTCOMES else "pending"
        elif not outcome:
            outcome = "missed"
        strip.append(
            {
                "day": day,
                "claimed": confirmed,
                "outcome": outcome,
                "is_today": day == today,
                "credit_at": entry.get("credit_at"),
                "amount": entry.get("amount") if confirmed else None,
            }
        )

    # Last run failure determines error state for today.
    status = "ok" if claimed_today else "pending"
    status_reason = "daily credit confirmed" if claimed_today else "not claimed yet for today's Beijing day"
    if not claimed_today and last_run:
        outcome = last_run.get("outcome", "")
        if outcome in FAILURE_OUTCOMES:
            status = "error"
            status_reason = last_run.get("reason") or outcome
        elif last_run.get("beijing_day") == today and outcome in ("claimed", "already_claimed"):
            status = "ok"
            status_reason = "daily credit confirmed"

    yesterday = (today_date - timedelta(days=1)).isoformat()
    y_entry = day_record(yesterday)
    missed_yesterday = not bool(y_entry.get("confirmed"))

    recent_log = []
    try:
        with open(LOG_FILE, "r", encoding="utf-8", errors="replace") as fh:
            lines = [ln.rstrip("\n") for ln in fh if ln.strip()]
        recent_log = lines[-6:]
    except Exception:
        pass

    return {
        "installed": os.path.isdir(DIR),
        "today_beijing": today,
        "beijing_reset_utc": reset_utc.isoformat(),
        "claimed_today": claimed_today,
        "status": status,
        "status_reason": status_reason,
        "missed_yesterday": missed_yesterday,
        "last_run": last_run,
        "last_success_day": last_success,
        "last_credit": last_credit,
        "today": {
            "day": today,
            "claimed": claimed_today,
            "outcome": today_entry.get("outcome"),
            "credit_at": today_entry.get("credit_at"),
            "amount": today_entry.get("amount"),
        },
        "balance": (
            cache.get("balance")
            if cache.get("generated_at")
            and (
                not last_run
                or (last_run.get("finished_at") or "") < cache.get("generated_at")
            )
            else (last_run or {}).get("balance_after")
            if (last_run or {}).get("balance_after") is not None
            else cache.get("balance")
        ),
        "quota_per_unit": cache.get("quota_per_unit"),
        "strip": strip,
        "last_log_line": recent_log[-1] if recent_log else "",
        "recent_log": recent_log,
        "site_cache": {
            "generated_at": cache.get("generated_at"),
            "claimed_days": sorted(cache_claimed),
            "missing_days": cache.get("missing_days") or [],
            "claimed_today": cache_claimed_today,
        },
    }


def main():
    out = {
        "ok": True,
        "generated_at": datetime.now(UTC).isoformat(),
        "now_utc": datetime.now(UTC).isoformat(),
        "today_beijing": beijing_day(),
        "agentrouter": agentrouter_status(),
        "timers": timers_status(),
    }
    print(json.dumps(out))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:  # keep stdout valid JSON for the shell
        print(json.dumps({"ok": False, "error": str(exc)}))
        sys.exit(1)
