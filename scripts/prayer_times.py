#!/usr/bin/env python3
"""Offline prayer time calculation.

Computes daily prayer times locally from coordinates using standard solar
position equations (NOAA / Jean Meeus, low precision). No network access and no
third-party dependencies.

CLI:
    python3 scripts/prayer_times.py --lat 33.5731 --lon -7.5898 \
        --tz Africa/Casablanca --method morocco --days 2

Output is JSON on stdout. On error a short message is written to stderr and the
process exits non-zero.
"""

from __future__ import annotations

import argparse
import bisect
import json
import math
import os
import sys
import time
from dataclasses import dataclass
from datetime import date as Date
from datetime import datetime, time as Time
from datetime import timedelta, timezone
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

# ---------------------------------------------------------------------------
# Calculation methods
# ---------------------------------------------------------------------------

# angle fields are sun depression angles in degrees below the horizon.
# isha_minutes, when set, overrides isha_angle (Isha = Maghrib + minutes).
# maghrib_angle, when set, is used instead of sunset (Jafari/Tehran).
METHODS: dict[str, dict] = {
    "mwl": {"fajr": 18.0, "isha": 17.0},
    "egypt": {"fajr": 19.5, "isha": 17.5},
    "karachi": {"fajr": 18.0, "isha": 18.0},
    "makkah": {"fajr": 18.5, "isha": 90.0, "isha_minutes": True},
    "dubai": {"fajr": 18.2, "isha": 18.2},
    "isna": {"fajr": 15.0, "isha": 15.0},
    "kuwait": {"fajr": 18.0, "isha": 17.5},
    "qatar": {"fajr": 18.0, "isha": 90.0, "isha_minutes": True},
    "singapore": {"fajr": 20.0, "isha": 18.0},
    "turkey": {"fajr": 18.0, "isha": 17.0},
    "tehran": {"fajr": 17.7, "isha": 14.0, "maghrib_angle": 4.5},
    "jafari": {"fajr": 16.0, "isha": 14.0, "maghrib_angle": 4.0},
    "france": {"fajr": 12.0, "isha": 12.0},
    "russia": {"fajr": 16.0, "isha": 15.0},
    "morocco": {"fajr": 19.0, "isha": 17.0},
    "custom": {"fajr": 18.0, "isha": 17.0},
}

METHOD_ALIASES = {
    "muslim_world_league": "mwl",
    "egyptian": "egypt",
    "egyptian_general_authority": "egypt",
    "umm_al_qura": "makkah",
    "umm_al_qurra": "makkah",
    "ummalqura": "makkah",
    "north_america": "isna",
    "diyanet": "turkey",
    "habous": "morocco",
    "ministry_of_habous": "morocco",
}

HIGH_LATITUDE_RULES = {"none", "middle_of_night", "one_seventh", "angle_based"}
HIGH_LATITUDE_ALIASES = {
    "middle": "middle_of_night",
    "seventh": "one_seventh",
    "angle": "angle_based",
}

PRAYER_KEYS = ("fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha")
DEFAULT_ADJUSTMENTS = {key: 0 for key in PRAYER_KEYS}

# ---------------------------------------------------------------------------
# Hijri calendar (Umm al-Qura) with tabular fallback
# ---------------------------------------------------------------------------

# Umm al-Qura month lengths for 1343 AH .. 1500 AH (1896 months), encoded 2 bits
# per month: 0=28, 1=29, 2=30, 3=31 days. Derived from the Umm al-Qura month
# start table (Reduced Julian Day 23999 for 1343-01-01).
_UMM_START_RJD = 23999
_UMM_START_YEAR = 1343
_UMM_MONTH_COUNT = 1896
_UMM_LENGTHS_HEX = (
    "9a6a2a59999999d8a65a69695a69a5999a5c999a8e6659a69995a69999999a66966669999999a6599a59"
    "99999aa65969a9965999999a99999999999999999a9998a999999a99999999999999999a999a69999999"
    "99666a66659a666666999a5a99996965a99996669a9999996666669999999a65999a6966669999999999"
    "9a59a9a5999a59999a69999999999a999a6599999a59999a99599a9999699a65999a9966669999999a66"
    "666669a6599a666599a999666a665969a9965a69999999a66666669999669a66599a9996669a65969a99"
    "65a69a5966a66659a699996699a66599a9996669a6659aa6595aa69656a69996669a65999a66996669a6"
    "599a69965a9a65969a6966666999966a66659a69996669a59999a66666669a59969a96599a999666a665"
    "99a69966669999999a6696666a65966a69659a9999669a66599a69996669a65999a996666a59996a6666"
    "5a66999666a665969a9965a6a65969a6665a6699999999a6659a6999666a66596a9996669a65999a6666"
    "5a69a59699a9659a699996699a6599a6996666a65966a69659a6a59669a66599a669666669a6599a6996"
    "5a6a65969a6965a66a59999a66659a6999666a66599a699666699a5999a69665a6a59666a66599a99966"
    "69a59999a666666669a5966a"
)

HIJRI_MONTHS_EN = (
    "Muharram",
    "Safar",
    "Rabi' al-Awwal",
    "Rabi' al-Thani",
    "Jumada al-Ula",
    "Jumada al-Akhirah",
    "Rajab",
    "Sha'ban",
    "Ramadan",
    "Shawwal",
    "Dhu al-Qi'dah",
    "Dhu al-Hijjah",
)
HIJRI_MONTHS_AR = (
    "محرم",
    "صفر",
    "ربيع الأول",
    "ربيع الآخر",
    "جمادى الأولى",
    "جمادى الآخرة",
    "رجب",
    "شعبان",
    "رمضان",
    "شوال",
    "ذو القعدة",
    "ذو الحجة",
)


def _load_ummalqura_starts() -> list[int]:
    data = bytes.fromhex(_UMM_LENGTHS_HEX)
    # 2 bits per month, most-significant bits first.
    value = int.from_bytes(data, "big")
    total_bits = len(data) * 8
    starts = [_UMM_START_RJD]
    current = _UMM_START_RJD
    for i in range(_UMM_MONTH_COUNT):
        shift = total_bits - 2 * (i + 1)
        length = 28 + ((value >> shift) & 0b11)
        current += length
        starts.append(current)
    return starts


def _tabular_to_hijri(jd: float) -> tuple[int, int, int]:
    """Tabular Islamic (civil) calendar conversion from Julian Day."""
    epoch = 1948439.5
    jd = math.floor(jd) + 0.5
    year = math.floor(((30 * (jd - epoch)) + 10646) / 10631)
    month = min(12, math.ceil((jd - (29 + _tabular_to_jd(year, 1, 1))) / 29.5) + 1)
    day = int(jd - _tabular_to_jd(year, month, 1)) + 1
    return int(year), int(month), int(day)


def _tabular_to_jd(year: int, month: int, day: int) -> float:
    epoch = 1948439.5
    return (
        day
        + math.ceil(29.5 * (month - 1))
        + (year - 1) * 354
        + math.floor((3 + (11 * year)) / 30)
        + epoch
        - 1
    )


def to_hijri(gregorian: Date, adjust_days: int = 0) -> dict:
    """Convert a Gregorian date to a Hijri date dict (Umm al-Qura)."""
    ordinal = gregorian.toordinal() + adjust_days
    jdn = ordinal + 1721425
    rjd = jdn - 2400000
    starts = _UMM_MONTH_STARTS
    if starts[0] <= rjd < starts[-1]:
        index = bisect.bisect_right(starts, rjd) - 1
        months = index + (_UMM_START_YEAR - 1) * 12
        year = months // 12 + 1
        month = months % 12 + 1
        day = rjd - starts[index] + 1
    else:
        year, month, day = _tabular_to_hijri(gregorian.toordinal() + 1721424.5 + adjust_days)
    return {
        "day": day,
        "month": month,
        "year": year,
        "month_name": HIJRI_MONTHS_EN[month - 1],
        "month_name_ar": HIJRI_MONTHS_AR[month - 1],
        "adjust_days": adjust_days,
    }


_UMM_MONTH_STARTS = _load_ummalqura_starts()

# ---------------------------------------------------------------------------
# Solar position
# ---------------------------------------------------------------------------

J2000 = 2451545.0


def julian_day(dt: datetime) -> float:
    """Julian Day for an aware datetime (UTC instant)."""
    return dt.timestamp() / 86400.0 + 2440587.5


def _solar_position(jd: float) -> tuple[float, float]:
    """Return (declination_deg, equation_of_time_minutes) for a Julian Day (UT)."""
    t = (jd - J2000) / 36525.0
    l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)) % 360.0
    m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
    m_rad = math.radians(m)
    e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
    c = (
        math.sin(m_rad) * (1.914602 - t * (0.004817 + 0.000014 * t))
        + math.sin(2 * m_rad) * (0.019993 - 0.000101 * t)
        + math.sin(3 * m_rad) * 0.000289
    )
    true_long = l0 + c
    omega = 125.04 - 1934.136 * t
    app_long = true_long - 0.00569 - 0.00478 * math.sin(math.radians(omega))
    mean_obliq = 23.0 + (26.0 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60.0) / 60.0
    obliq = mean_obliq + 0.00256 * math.cos(math.radians(omega))
    decl = math.asin(math.sin(math.radians(obliq)) * math.sin(math.radians(app_long)))
    y = math.tan(math.radians(obliq) / 2.0) ** 2
    l0_rad = math.radians(l0)
    eot = 4.0 * math.degrees(
        y * math.sin(2 * l0_rad)
        - 2 * e * math.sin(m_rad)
        + 4 * e * y * math.sin(m_rad) * math.cos(2 * l0_rad)
        - 0.5 * y * y * math.sin(4 * l0_rad)
        - 1.25 * e * e * math.sin(2 * m_rad)
    )
    return math.degrees(decl), eot


def _hour_angle(latitude: float, declination: float, altitude: float) -> float | None:
    """Hour angle in degrees for a given solar altitude, or None if impossible."""
    phi = math.radians(latitude)
    dec = math.radians(declination)
    alt = math.radians(altitude)
    denom = math.cos(phi) * math.cos(dec)
    if abs(denom) < 1e-12:
        return None
    cos_h = (math.sin(alt) - math.sin(phi) * math.sin(dec)) / denom
    if cos_h < -1.0 or cos_h > 1.0:
        return None
    return math.degrees(math.acos(cos_h))


def _solar_noon_utc(target: Date, tz: ZoneInfo, longitude: float) -> datetime:
    """Find the UTC instant of solar noon that falls on `target` in `tz`."""
    # Start from local noon and adjust if the location/timezone mismatch moves
    # solar noon onto an adjacent local date.
    candidate = datetime(target.year, target.month, target.day, 12, 0, tzinfo=tz).astimezone(timezone.utc)
    for _ in range(3):
        day_start = datetime(candidate.year, candidate.month, candidate.day, tzinfo=timezone.utc)
        jd = julian_day(day_start + timedelta(hours=12))
        _, eot = _solar_position(jd)
        noon = day_start + timedelta(minutes=720.0 - 4.0 * longitude - eot)
        local_date = noon.astimezone(tz).date()
        if local_date == target:
            return noon
        candidate = noon + timedelta(days=1 if local_date < target else -1)
    return noon


@dataclass
class SunEvents:
    solar_noon: datetime
    declination: float
    sunrise: datetime | None
    sunset: datetime | None


def _sun_events(target: Date, latitude: float, longitude: float, tz: ZoneInfo) -> SunEvents:
    noon = _solar_noon_utc(target, tz, longitude)
    decl, _ = _solar_position(julian_day(noon))
    h_rise = _hour_angle(latitude, decl, -0.833)
    if h_rise is None:
        return SunEvents(noon, decl, None, None)
    offset = timedelta(hours=h_rise / 15.0)
    return SunEvents(noon, decl, noon - offset, noon + offset)


def _angle_time(noon: datetime, latitude: float, decl: float, altitude: float, morning: bool) -> datetime | None:
    h = _hour_angle(latitude, decl, altitude)
    if h is None:
        return None
    offset = timedelta(hours=h / 15.0)
    return noon - offset if morning else noon + offset


def _round_ms(ms: float) -> int:
    return int(math.floor(ms / 60000.0 + 0.5)) * 60000


def _event(dt: datetime | None, tz: ZoneInfo, status: str = "ok") -> dict:
    if dt is None:
        return {"epoch_ms": None, "iso": None, "status": "unavailable"}
    ms = _round_ms(dt.timestamp() * 1000.0)
    return {
        "epoch_ms": ms,
        "iso": datetime.fromtimestamp(ms / 1000.0, tz).isoformat(),
        "status": status,
    }


def _night_minutes(start: datetime | None, end: datetime | None) -> float | None:
    if start is None or end is None:
        return None
    minutes = (end - start).total_seconds() / 60.0
    return minutes if minutes > 0 else None


def compute_day(
    target: Date,
    latitude: float,
    longitude: float,
    tz: ZoneInfo,
    method_name: str,
    madhab: str,
    high_latitude_rule: str,
    adjustments: dict[str, int],
    method_overrides: dict | None = None,
) -> dict:
    method = dict(METHODS[method_name])
    if method_overrides:
        for key, value in method_overrides.items():
            if value is not None:
                method[key] = value

    events = _sun_events(target, latitude, longitude, tz)
    notes: list[str] = []
    times: dict[str, dict] = {}

    noon = events.solar_noon
    decl = events.declination
    sunrise = events.sunrise
    sunset = events.sunset

    def make_event(dt: datetime | None, status: str = "ok") -> dict:
        return _event(dt, tz, status)

    if sunrise is None or sunset is None:
        for key in PRAYER_KEYS:
            times[key] = make_event(None)
        notes.append("polar_day_or_night")
        return _day_payload(target, tz, times, notes)

    # Sunrise / sunset are computed with the standard refraction altitude.
    sunrise_dt = sunrise
    sunset_dt = sunset

    # Fajr
    fajr_dt = _angle_time(noon, latitude, decl, -float(method["fajr"]), morning=True)
    fajr_status = "ok"
    fajr_valid = fajr_dt is not None and fajr_dt < sunrise_dt
    if not fajr_valid:
        fajr_dt, fajr_status, note = _apply_high_latitude(
            "fajr",
            target,
            latitude,
            longitude,
            tz,
            high_latitude_rule,
            sunrise_dt,
            sunset_dt,
            angle=float(method["fajr"]),
        )
        if note:
            notes.append(note)

    # Dhuhr
    dhuhr_dt = noon

    # Asr: shadow factor 1 (standard) or 2 (Hanafi).
    shadow = 2.0 if madhab == "hanafi" else 1.0
    asr_altitude = math.degrees(
        math.atan(1.0 / (shadow + math.tan(math.radians(abs(latitude - decl)))))
    )
    asr_dt = _angle_time(noon, latitude, decl, asr_altitude, morning=False)

    # Maghrib
    maghrib_angle = method.get("maghrib_angle")
    if maghrib_angle is not None:
        maghrib_dt = _angle_time(noon, latitude, decl, -float(maghrib_angle), morning=False)
        maghrib_status = "ok" if maghrib_dt is not None else "unavailable"
    else:
        maghrib_dt = sunset_dt
        maghrib_status = "ok"

    # Isha
    isha_status = "ok"
    if method.get("isha_minutes"):
        isha_dt = maghrib_dt + timedelta(minutes=float(method["isha"])) if maghrib_dt is not None else None
    else:
        isha_dt = _angle_time(noon, latitude, decl, -float(method["isha"]), morning=False)
        isha_valid = isha_dt is not None and maghrib_dt is not None and isha_dt > maghrib_dt
        if not isha_valid:
            isha_dt, isha_status, note = _apply_high_latitude(
                "isha",
                target,
                latitude,
                longitude,
                tz,
                high_latitude_rule,
                sunrise_dt,
                sunset_dt,
                angle=float(method["isha"]),
            )
            if note:
                notes.append(note)

    raw = {
        "fajr": (fajr_dt, fajr_status),
        "sunrise": (sunrise_dt, "ok"),
        "dhuhr": (dhuhr_dt, "ok"),
        "asr": (asr_dt, "ok" if asr_dt is not None else "unavailable"),
        "maghrib": (maghrib_dt, maghrib_status),
        "isha": (isha_dt, isha_status),
    }

    for key in PRAYER_KEYS:
        dt, status = raw[key]
        if dt is not None:
            delta = int(adjustments.get(key, 0) or 0)
            if delta:
                dt = dt + timedelta(minutes=delta)
        times[key] = make_event(dt, status)

    return _day_payload(target, tz, times, notes)


def _apply_high_latitude(
    key: str,
    target: Date,
    latitude: float,
    longitude: float,
    tz: ZoneInfo,
    rule: str,
    sunrise: datetime,
    sunset: datetime,
    angle: float,
) -> tuple[datetime | None, str, str | None]:
    """Return (datetime, status, note) for a high-latitude fallback."""
    if rule == "none":
        return None, "unavailable", f"{key}_unavailable_high_latitude"

    if key == "fajr":
        prev_events = _sun_events(target - timedelta(days=1), latitude, longitude, tz)
        night = _night_minutes(prev_events.sunset, sunrise)
        anchor = sunrise
        direction = -1
    else:
        next_events = _sun_events(target + timedelta(days=1), latitude, longitude, tz)
        night = _night_minutes(sunset, next_events.sunrise)
        anchor = sunset
        direction = 1

    if night is None:
        return None, "unavailable", f"{key}_unavailable_high_latitude"

    if rule == "middle_of_night":
        portion = 0.5
    elif rule == "one_seventh":
        portion = 1.0 / 7.0
    elif rule == "angle_based":
        portion = min(1.0, max(0.0, angle / 60.0))
    else:
        return None, "unavailable", f"{key}_unavailable_high_latitude"

    return anchor + timedelta(minutes=direction * portion * night), "high_latitude_fallback", f"{key}_high_latitude_{rule}"


def _day_payload(target: Date, tz: ZoneInfo, times: dict[str, dict], notes: list[str]) -> dict:
    weekday = target.strftime("%A").lower()
    return {
        "date": target.isoformat(),
        "weekday": weekday,
        "is_friday": weekday == "friday",
        "times": times,
        "notes": notes,
    }


# ---------------------------------------------------------------------------
# Input normalization
# ---------------------------------------------------------------------------

def normalize_method(name: str) -> str:
    key = (name or "").strip().lower().replace(" ", "_").replace("-", "_")
    key = METHOD_ALIASES.get(key, key)
    if key not in METHODS:
        raise ValueError(f"unknown method: {name}")
    return key


def normalize_madhab(name: str) -> str:
    key = (name or "standard").strip().lower()
    if key in ("standard", "shafi", "shafi'i", "shafii", "maliki", "hanbali"):
        return "standard"
    if key == "hanafi":
        return "hanafi"
    raise ValueError(f"unknown madhab: {name}")


def normalize_high_latitude(name: str) -> str:
    key = (name or "middle_of_night").strip().lower().replace(" ", "_").replace("-", "_")
    key = HIGH_LATITUDE_ALIASES.get(key, key)
    if key not in HIGH_LATITUDE_RULES:
        raise ValueError(f"unknown high-latitude rule: {name}")
    return key


def normalize_adjustments(raw) -> dict[str, int]:
    result = dict(DEFAULT_ADJUSTMENTS)
    if not raw:
        return result
    if isinstance(raw, str):
        raw = json.loads(raw)
    if not isinstance(raw, dict):
        raise ValueError("adjustments must be an object")
    for key, value in raw.items():
        if key not in result:
            continue
        try:
            minutes = int(value)
        except (TypeError, ValueError):
            raise ValueError(f"invalid adjustment for {key}: {value}")
        result[key] = max(-60, min(60, minutes))
    return result


def resolve_timezone(name: str | None) -> ZoneInfo:
    if name:
        try:
            return ZoneInfo(name)
        except ZoneInfoNotFoundError:
            raise ValueError(f"unknown timezone: {name}")
    # Resolve the system timezone from /etc/localtime, then TZ, then the offset.
    localtime = "/etc/localtime"
    try:
        target = os.path.realpath(localtime)
        marker = "/zoneinfo/"
        if marker in target:
            return ZoneInfo(target.split(marker, 1)[1])
    except OSError:
        pass
    env_tz = os.environ.get("TZ")
    if env_tz:
        try:
            return ZoneInfo(env_tz)
        except ZoneInfoNotFoundError:
            pass
    return ZoneInfo(time.tzname[0] or "UTC")


def validate_coordinates(latitude: float, longitude: float) -> None:
    if not (math.isfinite(latitude) and math.isfinite(longitude)):
        raise ValueError("coordinates must be finite numbers")
    if latitude < -90.0 or latitude > 90.0:
        raise ValueError("latitude must be between -90 and 90")
    if longitude < -180.0 or longitude > 180.0:
        raise ValueError("longitude must be between -180 and 180")


def compute_schedule(
    latitude: float,
    longitude: float,
    timezone_name: str | None,
    method_name: str = "mwl",
    madhab: str = "standard",
    high_latitude_rule: str = "middle_of_night",
    adjustments=None,
    days: int = 2,
    start_date: Date | None = None,
    hijri_adjust_days: int = 0,
    method_overrides: dict | None = None,
) -> dict:
    validate_coordinates(latitude, longitude)
    tz = resolve_timezone(timezone_name)
    method = normalize_method(method_name)
    madhab_norm = normalize_madhab(madhab)
    rule = normalize_high_latitude(high_latitude_rule)
    adj = normalize_adjustments(adjustments)
    if start_date is None:
        start_date = datetime.now(tz).date()
    if days < 1 or days > 31:
        raise ValueError("days must be between 1 and 31")

    payload_days = []
    for offset in range(days):
        day = start_date + timedelta(days=offset)
        entry = compute_day(day, latitude, longitude, tz, method, madhab_norm, rule, adj, method_overrides)
        entry["hijri"] = to_hijri(day, hijri_adjust_days)
        payload_days.append(entry)

    return {
        "version": 1,
        "today": datetime.now(tz).date().isoformat(),
        "timezone": str(tz),
        "method": method,
        "madhab": madhab_norm,
        "high_latitude_rule": rule,
        "location": {"latitude": latitude, "longitude": longitude},
        "days": payload_days,
    }


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Compute offline prayer times as JSON.")
    parser.add_argument("--lat", type=float, required=True)
    parser.add_argument("--lon", type=float, required=True)
    parser.add_argument("--tz", default=None)
    parser.add_argument("--method", default="mwl")
    parser.add_argument("--madhab", default="standard")
    parser.add_argument("--high-lat", default="middle_of_night")
    parser.add_argument("--adjust", default=None, help="JSON object of per-prayer minute adjustments")
    parser.add_argument("--days", type=int, default=2)
    parser.add_argument("--date", default=None, help="YYYY-MM-DD start date (default: today in --tz)")
    parser.add_argument("--start-offset", type=int, default=0, help="Days relative to today when --date is omitted")
    parser.add_argument("--hijri-adjust", type=int, default=0)
    parser.add_argument("--fajr-angle", type=float, default=None)
    parser.add_argument("--isha-angle", type=float, default=None)
    parser.add_argument("--isha-minutes", type=float, default=None)
    parser.add_argument("--maghrib-angle", type=float, default=None)
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        start_date = None
        if args.date:
            try:
                start_date = Date.fromisoformat(args.date)
            except ValueError:
                raise ValueError(f"invalid date: {args.date}")
        elif args.start_offset:
            tz = resolve_timezone(args.tz)
            start_date = datetime.now(tz).date() + timedelta(days=args.start_offset)
        overrides = {}
        if args.fajr_angle is not None:
            overrides["fajr"] = args.fajr_angle
        if args.isha_angle is not None:
            overrides["isha"] = args.isha_angle
            overrides.pop("isha_minutes", None)
        if args.isha_minutes is not None:
            overrides["isha"] = args.isha_minutes
            overrides["isha_minutes"] = True
        if args.maghrib_angle is not None:
            overrides["maghrib_angle"] = args.maghrib_angle
        result = compute_schedule(
            latitude=args.lat,
            longitude=args.lon,
            timezone_name=args.tz,
            method_name=args.method,
            madhab=args.madhab,
            high_latitude_rule=args.high_lat,
            adjustments=args.adjust,
            days=args.days,
            start_date=start_date,
            hijri_adjust_days=args.hijri_adjust,
            method_overrides=overrides,
        )
    except (ValueError, json.JSONDecodeError) as exc:
        print(str(exc), file=sys.stderr)
        return 2
    json.dump(result, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
