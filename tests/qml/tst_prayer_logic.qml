import QtQuick
import QtTest
import "../../utils/scripts/prayer.js" as Logic

TestCase {
    name: "PrayerLogic"

    function _epoch(iso) {
        return Date.parse(iso);
    }

    function _entry(iso) {
        return {
            epoch_ms: iso ? _epoch(iso) : null,
            iso: iso,
            status: iso ? "ok" : "unavailable"
        };
    }

    function _schedule() {
        return {
            version: 1,
            today: "2026-12-17",
            timezone: "UTC",
            days: [
                {
                    date: "2026-12-17",
                    weekday: "thursday",
                    is_friday: false,
                    hijri: { day: 8, month: 7, year: 1448, month_name: "Rajab", month_name_ar: "رجب" },
                    times: {
                        fajr: _entry("2026-12-17T05:12:00+00:00"),
                        sunrise: _entry("2026-12-17T06:34:00+00:00"),
                        dhuhr: _entry("2026-12-17T12:48:00+00:00"),
                        asr: _entry("2026-12-17T16:42:00+00:00"),
                        maghrib: _entry("2026-12-17T19:01:00+00:00"),
                        isha: _entry("2026-12-17T20:23:00+00:00")
                    },
                    notes: []
                },
                {
                    date: "2026-12-18",
                    weekday: "friday",
                    is_friday: true,
                    hijri: { day: 9, month: 7, year: 1448, month_name: "Rajab", month_name_ar: "رجب" },
                    times: {
                        fajr: _entry("2026-12-18T05:12:00+00:00"),
                        sunrise: _entry("2026-12-18T06:34:00+00:00"),
                        dhuhr: _entry("2026-12-18T12:48:00+00:00"),
                        asr: _entry("2026-12-18T16:42:00+00:00"),
                        maghrib: _entry("2026-12-18T19:01:00+00:00"),
                        isha: _entry("2026-12-18T20:23:00+00:00")
                    },
                    notes: []
                }
            ]
        };
    }

    function test_defaultSettingsShape() {
        const s = Logic.defaultSettings();
        compare(s.enabled, true);
        compare(s.method, "morocco");
        compare(s.madhab, "standard");
        compare(s.high_latitude_rule, "none");
        compare(s.iqamah.enabled, false);
        compare(s.iqamah.jumuah, 15);
        compare(s.display.show_hijri, true);
        compare(s.notifications.enabled, false);
    }

    function test_normalizeSettingsRejectsInvalidValues() {
        const s = Logic.normalizeSettings({
            enabled: "yes",
            location: { mode: "weird", latitude: 999, longitude: "abc", label: 5 },
            method: "unknown",
            madhab: "nope",
            high_latitude_rule: "nope",
            adjustments: { fajr: 999, asr: -999, bogus: 4 },
            iqamah: { enabled: false, fajr: -5, jumuah: 500 },
            jumuah: { offset_minutes: 500 },
            display: { time_format: "99", hijri_adjust_days: 9, show_hijri: "no" },
            notifications: { enabled: "no", pre_minutes: 7, skipped_prayer_key: "bad" }
        });
        compare(s.enabled, true);
        compare(s.location.mode, "manual");
        compare(s.location.latitude, null);
        compare(s.location.longitude, null);
        compare(s.location.label, "");
        compare(s.method, "morocco");
        compare(s.madhab, "standard");
        compare(s.high_latitude_rule, "none");
        compare(s.adjustments.fajr, 60);
        compare(s.adjustments.asr, -60);
        compare(s.adjustments.bogus, undefined);
        compare(s.iqamah.enabled, false);
        compare(s.iqamah.fajr, 0);
        compare(s.iqamah.jumuah, 180);
        compare(s.jumuah.offset_minutes, 60);
        compare(s.display.time_format, "system");
        compare(s.display.hijri_adjust_days, 2);
        compare(s.display.show_hijri, true);
        compare(s.notifications.enabled, false);
        compare(s.notifications.pre_minutes, 0);
        compare(s.notifications.skipped_prayer_key, "");
    }

    function test_normalizeSettingsKeepsValidValues() {
        const s = Logic.normalizeSettings({
            location: { mode: "manual", latitude: 33.5, longitude: -7.5, label: "Casablanca", timezone: "Africa/Casablanca" },
            method: "morocco",
            madhab: "hanafi",
            adjustments: { fajr: 2 },
            notifications: { enabled: true, pre_minutes: 10, skipped_prayer_key: "2026-12-17:asr" }
        });
        compare(s.location.mode, "manual");
        compare(s.location.latitude, 33.5);
        compare(s.location.longitude, -7.5);
        compare(s.method, "morocco");
        compare(s.madhab, "standard");
        compare(s.adjustments.fajr, 2);
        compare(s.notifications.pre_minutes, 10);
        compare(s.notifications.skipped_prayer_key, "2026-12-17:asr");
    }

    function test_parseScheduleRejectsBadData() {
        verify(!Logic.parseSchedule("not json").ok);
        verify(!Logic.parseSchedule("{}").ok);
        verify(!Logic.parseSchedule({ days: [] }).ok);
        verify(Logic.parseSchedule(_schedule()).ok);
    }

    function test_nextPrayerBeforeAndAfter() {
        const s = Logic.normalizeSettings({});
        const schedule = _schedule();
        const nextBefore = Logic.findNextPrayer(schedule, s, _epoch("2026-12-17T10:00:00+00:00"));
        compare(nextBefore.key, "dhuhr");
        compare(nextBefore.date, "2026-12-17");
        const nextAfter = Logic.findNextPrayer(schedule, s, _epoch("2026-12-17T20:30:00+00:00"));
        compare(nextAfter.key, "fajr");
        compare(nextAfter.date, "2026-12-18");
        const nextExact = Logic.findNextPrayer(schedule, s, _epoch("2026-12-17T12:48:00+00:00"));
        compare(nextExact.key, "asr");
    }

    function test_previousEventAndProgress() {
        const s = Logic.normalizeSettings({});
        const schedule = _schedule();
        const now = _epoch("2026-12-17T10:00:00+00:00");
        const prev = Logic.findPreviousEvent(schedule, s, now);
        compare(prev.key, "sunrise");
        const next = Logic.findNextPrayer(schedule, s, now);
        const frac = Logic.progressFraction(prev, next, now);
        verify(frac > 0 && frac < 1);
        const early = Logic.findPreviousEvent(schedule, s, _epoch("2026-12-17T05:30:00+00:00"));
        compare(early.key, "fajr");
    }

    function test_rowsAndIqamah() {
        const s = Logic.normalizeSettings({ iqamah: { enabled: true } });
        const schedule = _schedule();
        const now = _epoch("2026-12-17T10:00:00+00:00");
        const next = Logic.findNextPrayer(schedule, s, now);
        const rows = Logic.buildRows(schedule.days[0], s, next, now, false);
        compare(rows.length, 6);
        compare(rows[0].key, "fajr");
        compare(rows[0].passed, true);
        compare(rows[1].key, "sunrise");
        compare(rows[1].badge, "");
        compare(rows[2].key, "dhuhr");
        compare(rows[2].timeText, "12:48");
        compare(rows[2].isNext, true);
        compare(rows[2].iqamahText, "12:58");
        compare(rows[3].key, "asr");
        compare(rows[3].passed, false);
        compare(rows[3].isNext, false);
    }

    function test_sunriseHiddenAndTwelveHour() {
        const s = Logic.normalizeSettings({ display: { show_sunrise: false, time_format: "12" } });
        const schedule = _schedule();
        const now = _epoch("2026-12-17T10:00:00+00:00");
        const next = Logic.findNextPrayer(schedule, s, now);
        const rows = Logic.buildRows(schedule.days[0], s, next, now, true);
        compare(rows.length, 5);
        compare(rows[0].timeText, "5:12 AM");
        compare(rows[1].key, "dhuhr");
        compare(rows[1].timeText, "12:48 PM");
    }

    function test_fridayJumuahReplacesDhuhr() {
        const s = Logic.normalizeSettings({ iqamah: { enabled: true } });
        const schedule = _schedule();
        const now = _epoch("2026-12-18T09:00:00+00:00");
        const next = Logic.findNextPrayer(schedule, s, now);
        compare(next.key, "jumuah");
        compare(next.date, "2026-12-18");
        const rows = Logic.buildRows(schedule.days[1], s, next, now, false);
        compare(rows.length, 6);
        const keys = rows.map(r => r.key);
        verify(keys.indexOf("jumuah") >= 0);
        compare(keys.indexOf("dhuhr"), -1);
        const jumuah = rows.filter(r => r.key === "jumuah")[0];
        compare(jumuah.badge, "FRIDAY");
        compare(jumuah.timeText, "12:48");
        compare(jumuah.iqamahText, "13:03");
        compare(jumuah.isNext, true);
        const prev = Logic.findPreviousEvent(schedule, s, now);
        compare(prev.key, "sunrise");
    }

    function test_jumuahOffset() {
        const s = Logic.normalizeSettings({ jumuah: { offset_minutes: -10 }, iqamah: { enabled: true, jumuah: 20 } });
        const schedule = _schedule();
        const now = _epoch("2026-12-18T09:00:00+00:00");
        const next = Logic.findNextPrayer(schedule, s, now);
        compare(next.iso, "2026-12-18T12:38:00+00:00");
        const rows = Logic.buildRows(schedule.days[1], s, next, now, false);
        const jumuah = rows.filter(r => r.key === "jumuah")[0];
        compare(jumuah.timeText, "12:38");
        compare(jumuah.iqamahText, "12:58");
    }

    function test_countdownFormatting() {
        compare(Logic.formatCountdown(2 * 3600000 + 14 * 60000 + 37000, true), "02:14:37");
        compare(Logic.formatCountdown(2 * 3600000 + 14 * 60000 + 37000, false), "02:14");
        compare(Logic.formatCountdown(-5, true), "00:00:00");
        compare(Logic.formatCountdown(0, true), "00:00:00");
        compare(Logic.formatSignedCountdown(2 * 3600000 + 14 * 60000 + 37000, true), "-02:14:37");
        compare(Logic.formatSignedCountdown(65000, false), "-00:01");
        compare(Logic.formatSignedCountdown(-5000, true), "+00:00:05");
        compare(Logic.formatSignedCountdown(0, true), "00:00:00");
        const parts = Logic.countdownParts(2 * 3600000 + 14 * 60000 + 37000, true);
        compare(parts.sign, "-");
        compare(parts.hours, "02");
        compare(parts.minutes, "14");
        compare(parts.seconds, "37");
        compare(parts.showSeconds, true);
        const noSeconds = Logic.countdownParts(-65000, false);
        compare(noSeconds.sign, "+");
        compare(noSeconds.hours, "00");
        compare(noSeconds.minutes, "01");
        compare(noSeconds.seconds, "");
        compare(noSeconds.showSeconds, false);
        compare(Logic.countdownUrgent(15 * 60 * 1000), true);
        compare(Logic.countdownUrgent(-15 * 60 * 1000), true);
        compare(Logic.countdownUrgent(15 * 60 * 1000 + 1), false);
        compare(Logic.countdownUrgent(0), true);
        compare(Logic.countdownUrgent(NaN), false);
    }

    function test_addMinutesAcrossHourAndDay() {
        compare(Logic.addMinutesToIso("2026-12-17T23:50:00+01:00", 20), "2026-12-18T00:10:00+01:00");
        compare(Logic.addMinutesToIso("2026-12-17T12:48:00+00:00", 15), "2026-12-17T13:03:00+00:00");
        compare(Logic.addMinutesToIso("bad", 5), null);
    }

    function test_notificationsAndSkip() {
        const base = _schedule();
        const s = Logic.normalizeSettings({ notifications: { enabled: true, pre_minutes: 10 } });
        const now = _epoch("2026-12-17T10:00:00+00:00");
        const first = Logic.nextNotification(base, s, now);
        compare(first.kind, "pre");
        compare(first.event.key, "dhuhr");
        compare(first.epoch_ms, _epoch("2026-12-17T12:38:00+00:00"));
        const skipped = Logic.normalizeSettings({ notifications: { enabled: true, pre_minutes: 10, skipped_prayer_key: "2026-12-17:dhuhr" } });
        const afterSkip = Logic.nextNotification(base, skipped, now);
        compare(afterSkip.event.key, "asr");
        const disabled = Logic.normalizeSettings({ notifications: { enabled: false } });
        compare(Logic.nextNotification(base, disabled, now), null);
    }

    function test_citySearch() {
        const defaults = Logic.defaultSettings();
        compare(defaults.location.mode, "manual");
        const normalized = Logic.normalizeSettings({ location: { mode: "auto" } });
        compare(normalized.location.mode, "manual");
        const fes = Logic.findCity("Fes");
        verify(fes !== null);
        compare(fes.latitude, 34.0181);
        compare(Logic.findCity("Imzourne").longitude, -3.8556);
        const matches = Logic.searchCities("beni");
        verify(matches.length >= 1);
        compare(matches[0].name, "Beni Mellal");
        verify(Logic.searchCities("").length >= 40);
        compare(Logic.searchCities("zzz").length, 0);
    }

    function test_hijriAndLabels() {
        const schedule = _schedule();
        compare(Logic.hijriText(schedule.days[0], null, false), "8 Rajab 1448 AH");
        compare(Logic.hijriText(schedule.days[0], null, true), "8 رجب 1448 هـ");
        compare(Logic.methodLabel("morocco"), "Morocco (Habous)");
        compare(Logic.prayerLabel("jumuah"), "Jumu'ah");
    }

    function test_findTodayUsesCurrentTime() {
        const schedule = _schedule();
        const day17 = Logic.findToday(schedule, _epoch("2026-12-17T10:00:00+00:00"));
        compare(day17.date, "2026-12-17");
        const day18 = Logic.findToday(schedule, _epoch("2026-12-18T01:00:00+00:00"));
        compare(day18.date, "2026-12-18");
        // Even with a stale schedule.today, the live clock picks the right day.
        const stale = JSON.parse(JSON.stringify(schedule));
        stale.today = "2026-12-17";
        compare(Logic.findToday(stale, _epoch("2026-12-18T01:00:00+00:00")).date, "2026-12-18");
        // Offset-aware date key (fixture ISO entries are +00:00).
        compare(Logic.scheduleDateKey(schedule, _epoch("2026-12-18T00:30:00+00:00")), "2026-12-18");
        // Without nowMs, falls back to schedule.today.
        compare(Logic.findToday(schedule).date, "2026-12-17");
    }

    function test_cachedEventsAndDayHelpers() {
        const schedule = _schedule();
        const s = Logic.normalizeSettings({});
        const now = _epoch("2026-12-17T10:00:00+00:00");
        const events = Logic.allEvents(schedule, s);
        const next = Logic.findNextPrayerIn(events, now);
        compare(next.key, "dhuhr");
        const prev = Logic.findPreviousEventIn(events, now);
        compare(prev.key, "sunrise");
        compare(Logic.findNextPrayer(schedule, s, now).key, "dhuhr");
        compare(Logic.findPreviousEvent(schedule, s, now).key, "sunrise");
        compare(Logic.findNextPrayerIn(null, now), null);
        compare(Logic.findPreviousEventIn([], now), null);
        compare(Logic.scheduleOffsetMinutes(schedule, now), 0);
        compare(Logic.localDateKey(now, 60), "2026-12-17");
        compare(Logic.localDateKey(_epoch("2026-12-17T23:30:00+00:00"), 60), "2026-12-18");
        compare(Logic.findDay(schedule, "2026-12-18").date, "2026-12-18");
        compare(Logic.findDay(schedule, "2099-01-01").date, "2026-12-17");
        compare(Logic.needsRollover(schedule, "2026-12-17"), false);
        compare(Logic.needsRollover(schedule, "2026-12-18"), true);
        compare(Logic.needsRollover(schedule, ""), false);
        compare(Logic.MOROCCO_TIMEZONE, "Africa/Casablanca");
    }
}
