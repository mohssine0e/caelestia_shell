import json
import math
import subprocess
import sys
import unittest
from datetime import date
from pathlib import Path

from scripts import prayer_times as pt

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "scripts" / "prayer_times.py"


def _times(result, index=0):
    day = result["days"][index]
    out = {}
    for key, value in day["times"].items():
        out[key] = value["iso"][11:16] if value["iso"] else None
    return out


class SolarEngineReferenceTests(unittest.TestCase):
    """Reference values cross-checked against established prayer calendars."""

    def test_cairo_egypt_method(self):
        result = pt.compute_schedule(
            30.0444, 31.2357, "Africa/Cairo", "egypt", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
        )
        self.assertEqual(
            _times(result),
            {"fajr": "05:12", "sunrise": "06:45", "dhuhr": "11:51",
             "asr": "14:39", "maghrib": "16:58", "isha": "18:21"},
        )

    def test_makkah_umm_al_qura(self):
        result = pt.compute_schedule(
            21.4225, 39.8262, "Asia/Riyadh", "makkah", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
        )
        self.assertEqual(
            _times(result),
            {"fajr": "05:30", "sunrise": "06:52", "dhuhr": "12:17",
             "asr": "15:21", "maghrib": "17:42", "isha": "19:12"},
        )

    def test_karachi_method(self):
        result = pt.compute_schedule(
            24.8607, 67.0011, "Asia/Karachi", "karachi", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
        )
        expected = {"fajr": "05:49", "sunrise": "07:10", "dhuhr": "12:28",
                    "asr": "15:26", "maghrib": "17:46", "isha": "19:07"}
        got = _times(result)
        for key, value in expected.items():
            self.assertLessEqual(abs(_minutes(got[key]) - _minutes(value)), 1, key)

    def test_new_york_mwl(self):
        result = pt.compute_schedule(
            40.7128, -74.0060, "America/New_York", "mwl", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
        )
        expected = {"fajr": "05:36", "sunrise": "07:14", "dhuhr": "11:52",
                    "asr": "14:13", "maghrib": "16:30", "isha": "18:03"}
        got = _times(result)
        for key, value in expected.items():
            self.assertLessEqual(abs(_minutes(got[key]) - _minutes(value)), 1, key)

    def test_sydney_southern_hemisphere(self):
        result = pt.compute_schedule(
            -33.8688, 151.2093, "Australia/Sydney", "mwl", "standard", "middle_of_night",
            start_date=date(2026, 6, 21), days=1,
        )
        self.assertEqual(
            _times(result),
            {"fajr": "05:31", "sunrise": "07:00", "dhuhr": "11:57",
             "asr": "14:36", "maghrib": "16:54", "isha": "18:18"},
        )

    def test_london_summer_angle_based(self):
        result = pt.compute_schedule(
            51.5074, -0.1278, "Europe/London", "mwl", "standard", "angle_based",
            start_date=date(2026, 6, 21), days=1,
        )
        self.assertEqual(
            _times(result),
            {"fajr": "02:31", "sunrise": "04:43", "dhuhr": "13:02",
             "asr": "17:25", "maghrib": "21:22", "isha": "23:27"},
        )
        self.assertIn("fajr_high_latitude_angle_based", result["days"][0]["notes"])

    def test_oslo_summer_angle_based(self):
        result = pt.compute_schedule(
            59.9139, 10.7522, "Europe/Oslo", "mwl", "standard", "angle_based",
            start_date=date(2026, 6, 21), days=1,
        )
        self.assertEqual(
            _times(result),
            {"fajr": "02:21", "sunrise": "03:54", "dhuhr": "13:19",
             "asr": "18:00", "maghrib": "22:44", "isha": "00:12"},
        )


class MadhabAndAdjustmentTests(unittest.TestCase):
    def test_hanafi_asr_is_later(self):
        standard = pt.compute_schedule(
            30.0444, 31.2357, "Africa/Cairo", "egypt", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
        )
        hanafi = pt.compute_schedule(
            30.0444, 31.2357, "Africa/Cairo", "egypt", "hanafi", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
        )
        self.assertEqual(_times(standard)["asr"], "14:39")
        self.assertEqual(_times(hanafi)["asr"], "15:21")
        self.assertEqual(_times(standard)["dhuhr"], _times(hanafi)["dhuhr"])

    def test_per_prayer_adjustments(self):
        base = pt.compute_schedule(
            30.0444, 31.2357, "Africa/Cairo", "egypt", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
        )
        adjusted = pt.compute_schedule(
            30.0444, 31.2357, "Africa/Cairo", "egypt", "standard", "middle_of_night",
            adjustments={"fajr": 5, "dhuhr": -2, "isha": 3},
            start_date=date(2026, 12, 17), days=1,
        )
        self.assertEqual(_minutes(_times(adjusted)["fajr"]) - _minutes(_times(base)["fajr"]), 5)
        self.assertEqual(_minutes(_times(adjusted)["dhuhr"]) - _minutes(_times(base)["dhuhr"]), -2)
        self.assertEqual(_minutes(_times(adjusted)["isha"]) - _minutes(_times(base)["isha"]), 3)
        self.assertEqual(_times(adjusted)["asr"], _times(base)["asr"])

    def test_adjustments_are_clamped(self):
        self.assertEqual(pt.normalize_adjustments({"fajr": 999})["fajr"], 60)
        self.assertEqual(pt.normalize_adjustments({"fajr": -999})["fajr"], -60)
        with self.assertRaises(ValueError):
            pt.normalize_adjustments("not-json")

    def test_custom_method_overrides(self):
        result = pt.compute_schedule(
            30.0444, 31.2357, "Africa/Cairo", "custom", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
            method_overrides={"fajr": 15.0, "isha": 15.0},
        )
        self.assertEqual(_times(result)["fajr"], "05:34")


class TimezoneAndDstTests(unittest.TestCase):
    def test_new_york_spring_forward(self):
        # 2026-03-08 02:00 local clocks jump from EST to EDT.
        result = pt.compute_schedule(
            40.7128, -74.0060, "America/New_York", "mwl", "standard", "middle_of_night",
            start_date=date(2026, 3, 8), days=1,
        )
        day = result["days"][0]
        self.assertTrue(day["times"]["dhuhr"]["iso"].endswith("-04:00"))
        self.assertEqual(_times(result)["sunrise"], "07:19")
        self.assertEqual(_times(result)["dhuhr"], "13:07")

    def test_london_spring_forward(self):
        result = pt.compute_schedule(
            51.5074, -0.1278, "Europe/London", "mwl", "standard", "middle_of_night",
            start_date=date(2026, 3, 29), days=1,
        )
        day = result["days"][0]
        self.assertTrue(day["times"]["dhuhr"]["iso"].endswith("+01:00"))
        self.assertEqual(_times(result)["dhuhr"], "13:05")

    def test_date_line_far_east_and_west(self):
        auckland = pt.compute_schedule(
            -36.8485, 174.7633, "Pacific/Auckland", "mwl", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
        )
        honolulu = pt.compute_schedule(
            21.3069, -157.8583, "Pacific/Honolulu", "mwl", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=1,
        )
        self.assertEqual(auckland["days"][0]["date"], "2026-12-17")
        self.assertEqual(honolulu["days"][0]["date"], "2026-12-17")
        self.assertTrue(auckland["days"][0]["times"]["dhuhr"]["iso"].startswith("2026-12-17"))
        self.assertTrue(honolulu["days"][0]["times"]["dhuhr"]["iso"].startswith("2026-12-17"))

    def test_unknown_timezone_rejected(self):
        with self.assertRaises(ValueError):
            pt.resolve_timezone("Mars/Olympus_Mons")


class HighLatitudeTests(unittest.TestCase):
    def test_middle_of_night(self):
        result = pt.compute_schedule(
            51.5074, -0.1278, "Europe/London", "mwl", "standard", "middle_of_night",
            start_date=date(2026, 6, 21), days=1,
        )
        self.assertEqual(_times(result)["fajr"], "01:02")
        self.assertEqual(_times(result)["isha"], "01:02")
        self.assertEqual(result["days"][0]["times"]["fajr"]["status"], "high_latitude_fallback")

    def test_one_seventh(self):
        result = pt.compute_schedule(
            51.5074, -0.1278, "Europe/London", "mwl", "standard", "one_seventh",
            start_date=date(2026, 6, 21), days=1,
        )
        self.assertEqual(_times(result)["fajr"], "03:40")
        self.assertEqual(_times(result)["isha"], "22:25")

    def test_none_marks_unavailable(self):
        result = pt.compute_schedule(
            51.5074, -0.1278, "Europe/London", "mwl", "standard", "none",
            start_date=date(2026, 6, 21), days=1,
        )
        day = result["days"][0]
        self.assertIsNone(day["times"]["fajr"]["iso"])
        self.assertEqual(day["times"]["fajr"]["status"], "unavailable")
        self.assertIsNone(day["times"]["isha"]["iso"])
        self.assertEqual(day["times"]["dhuhr"]["status"], "ok")
        self.assertIn("fajr_unavailable_high_latitude", day["notes"])

    def test_polar_day_is_unavailable(self):
        result = pt.compute_schedule(
            69.6492, 18.9553, "Europe/Oslo", "mwl", "standard", "angle_based",
            start_date=date(2026, 6, 21), days=1,
        )
        day = result["days"][0]
        self.assertIn("polar_day_or_night", day["notes"])
        for key in pt.PRAYER_KEYS:
            self.assertEqual(day["times"][key]["status"], "unavailable")
            self.assertIsNone(day["times"][key]["epoch_ms"])


class HijriTests(unittest.TestCase):
    def test_mockup_dates(self):
        self.assertEqual(pt.to_hijri(date(2026, 12, 17))["day"], 8)
        self.assertEqual(pt.to_hijri(date(2026, 12, 17))["month_name"], "Rajab")
        self.assertEqual(pt.to_hijri(date(2026, 12, 17))["year"], 1448)
        self.assertEqual(pt.to_hijri(date(2026, 12, 18))["day"], 9)

    def test_ramadan_and_shawwal(self):
        self.assertEqual(pt.to_hijri(date(2026, 2, 18))["month"], 9)
        self.assertEqual(pt.to_hijri(date(2026, 2, 18))["day"], 1)
        self.assertEqual(pt.to_hijri(date(2026, 3, 20))["month"], 10)
        self.assertEqual(pt.to_hijri(date(2026, 3, 20))["day"], 1)

    def test_range_boundaries(self):
        first = pt.to_hijri(date(1924, 8, 1))
        self.assertEqual((first["year"], first["month"], first["day"]), (1343, 1, 1))
        last = pt.to_hijri(date(2077, 11, 16))
        self.assertEqual((last["year"], last["month"], last["day"]), (1500, 12, 30))

    def test_tabular_fallback_outside_range(self):
        result = pt.to_hijri(date(2100, 1, 1))
        self.assertGreater(result["year"], 1500)
        self.assertTrue(1 <= result["month"] <= 12)
        self.assertTrue(1 <= result["day"] <= 30)

    def test_adjust_days(self):
        base = pt.to_hijri(date(2026, 12, 17))
        shifted = pt.to_hijri(date(2026, 12, 17), adjust_days=1)
        self.assertEqual(shifted["day"], base["day"] + 1)
        self.assertEqual(shifted["adjust_days"], 1)

    def test_arabic_month_names(self):
        self.assertEqual(pt.to_hijri(date(2026, 12, 17))["month_name_ar"], "رجب")


class DayMetadataTests(unittest.TestCase):
    def test_friday_flag(self):
        thursday = pt.compute_schedule(
            21.4225, 39.8262, "Asia/Riyadh", "makkah", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=2,
        )
        self.assertFalse(thursday["days"][0]["is_friday"])
        self.assertEqual(thursday["days"][0]["weekday"], "thursday")
        self.assertTrue(thursday["days"][1]["is_friday"])
        self.assertEqual(thursday["days"][1]["weekday"], "friday")

    def test_two_days_cross_midnight(self):
        result = pt.compute_schedule(
            21.4225, 39.8262, "Asia/Riyadh", "makkah", "standard", "middle_of_night",
            start_date=date(2026, 12, 17), days=2,
        )
        self.assertEqual([d["date"] for d in result["days"]], ["2026-12-17", "2026-12-18"])
        self.assertLess(result["days"][0]["times"]["isha"]["epoch_ms"],
                        result["days"][1]["times"]["fajr"]["epoch_ms"])


class ValidationAndCliTests(unittest.TestCase):
    def test_invalid_coordinates(self):
        with self.assertRaises(ValueError):
            pt.compute_schedule(91, 0, "UTC")
        with self.assertRaises(ValueError):
            pt.compute_schedule(0, 181, "UTC")
        with self.assertRaises(ValueError):
            pt.compute_schedule(math.nan, 0, "UTC")

    def test_unknown_method_and_madhab(self):
        with self.assertRaises(ValueError):
            pt.compute_schedule(0, 0, "UTC", "nope")
        with self.assertRaises(ValueError):
            pt.compute_schedule(0, 0, "UTC", "mwl", "nope")
        with self.assertRaises(ValueError):
            pt.compute_schedule(0, 0, "UTC", "mwl", "standard", "nope")

    def test_method_aliases(self):
        self.assertEqual(pt.normalize_method("Umm Al-Qura"), "makkah")
        self.assertEqual(pt.normalize_method("Muslim World League"), "mwl")
        self.assertEqual(pt.normalize_method("Diyanet"), "turkey")

    def test_cli_output_shape(self):
        proc = subprocess.run(
            [sys.executable, str(SCRIPT), "--lat", "30.0444", "--lon", "31.2357",
             "--tz", "Africa/Cairo", "--method", "egypt", "--date", "2026-12-17",
             "--days", "2", "--hijri-adjust", "1"],
            capture_output=True, text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        data = json.loads(proc.stdout)
        self.assertEqual(data["version"], 1)
        self.assertEqual(data["method"], "egypt")
        self.assertEqual(len(data["days"]), 2)
        day = data["days"][0]
        self.assertEqual(day["date"], "2026-12-17")
        self.assertEqual(day["hijri"]["adjust_days"], 1)
        self.assertEqual(set(day["times"]), set(pt.PRAYER_KEYS))
        for key in pt.PRAYER_KEYS:
            self.assertIn("epoch_ms", day["times"][key])
            self.assertIn("iso", day["times"][key])
            self.assertIn("status", day["times"][key])

    def test_cli_start_offset(self):
        proc = subprocess.run(
            [sys.executable, str(SCRIPT), "--lat", "30.0444", "--lon", "31.2357",
             "--tz", "Africa/Cairo", "--method", "egypt", "--days", "3",
             "--start-offset", "-1"],
            capture_output=True, text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        data = json.loads(proc.stdout)
        self.assertIn("today", data)
        dates = [d["date"] for d in data["days"]]
        self.assertEqual(len(dates), 3)
        self.assertEqual(dates[1], data["today"])

    def test_cli_error_exit_code(self):
        proc = subprocess.run(
            [sys.executable, str(SCRIPT), "--lat", "95", "--lon", "0", "--tz", "UTC"],
            capture_output=True, text=True,
        )
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("latitude", proc.stderr)
        self.assertEqual(proc.stdout.strip(), "")


def _minutes(hhmm: str) -> int:
    hours, minutes = hhmm.split(":")
    return int(hours) * 60 + int(minutes)


if __name__ == "__main__":
    unittest.main()
