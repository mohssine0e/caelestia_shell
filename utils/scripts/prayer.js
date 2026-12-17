.pragma library

// Pure prayer-time helpers shared by services/PrayerTimes.qml, the dashboard
// tab and tests/qml/tst_prayer_logic.qml.

var PRAYER_KEYS = ["fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha"];

var METHOD_IDS = [
    "mwl", "egypt", "karachi", "makkah", "dubai", "isna", "kuwait", "qatar",
    "singapore", "turkey", "tehran", "jafari", "france", "russia", "morocco", "custom"
];

var METHOD_LABELS = {
    mwl: "Muslim World League",
    egypt: "Egyptian General Authority",
    karachi: "University of Islamic Sciences, Karachi",
    makkah: "Umm al-Qura, Makkah",
    dubai: "Dubai",
    isna: "ISNA (North America)",
    kuwait: "Kuwait",
    qatar: "Qatar",
    singapore: "Singapore",
    turkey: "Turkey (Diyanet)",
    tehran: "Tehran",
    jafari: "Jafari",
    france: "France",
    russia: "Russia",
    morocco: "Morocco (Habous)",
    custom: "Custom"
};

var MADHAB_IDS = ["standard", "hanafi"];
var MADHAB_LABELS = {
    standard: "Standard (Shafi'i, Maliki, Hanbali)",
    hanafi: "Hanafi"
};

var HIGH_LATITUDE_IDS = ["middle_of_night", "angle_based", "one_seventh", "none"];
var HIGH_LATITUDE_LABELS = {
    middle_of_night: "Middle of the Night",
    angle_based: "Angle-Based",
    one_seventh: "One-Seventh of the Night",
    none: "None"
};

var TIME_FORMAT_IDS = ["system", "12", "24"];
var TIME_FORMAT_LABELS = {
    system: "Follow system",
    "12": "12-hour",
    "24": "24-hour"
};

var PRE_REMINDER_OPTIONS = [0, 5, 10, 15, 30];

function defaultSettings() {
    return {
        version: 1,
        enabled: true,
        location: {
            mode: "manual",
            latitude: null,
            longitude: null,
            label: "",
            timezone: ""
        },
        method: "mwl",
        madhab: "standard",
        high_latitude_rule: "middle_of_night",
        adjustments: {
            fajr: 0,
            sunrise: 0,
            dhuhr: 0,
            asr: 0,
            maghrib: 0,
            isha: 0
        },
        iqamah: {
            enabled: false,
            fajr: 15,
            dhuhr: 10,
            asr: 10,
            maghrib: 5,
            isha: 10,
            jumuah: 15
        },
        jumuah: {
            offset_minutes: 0
        },
        display: {
            time_format: "system",
            show_sunrise: true,
            show_seconds: true,
            show_hijri: true,
            hijri_adjust_days: 0
        },
        notifications: {
            enabled: false,
            pre_minutes: 0,
            skipped_prayer_key: ""
        }
    };
}

function _obj(value) {
    return value && typeof value === "object" && !Array.isArray(value) ? value : {};
}

function _int(value, fallback, min, max) {
    const n = Number(value);
    if (!isFinite(n))
        return fallback;
    return Math.max(min, Math.min(max, Math.round(n)));
}

function _bool(value, fallback) {
    return typeof value === "boolean" ? value : fallback;
}

function _string(value, fallback) {
    return typeof value === "string" ? value : fallback;
}

function _inList(value, list, fallback) {
    return list.indexOf(value) >= 0 ? value : fallback;
}

function _coord(value) {
    if (value === null || value === undefined || value === "")
        return null;
    const n = Number(value);
    if (!isFinite(n))
        return null;
    return n;
}

function normalizeSettings(raw) {
    const defaults = defaultSettings();
    const src = _obj(raw);
    const location = _obj(src.location);
    const adjustments = _obj(src.adjustments);
    const iqamah = _obj(src.iqamah);
    const jumuah = _obj(src.jumuah);
    const display = _obj(src.display);
    const notifications = _obj(src.notifications);

    let latitude = _coord(location.latitude);
    let longitude = _coord(location.longitude);
    if (latitude === null || latitude < -90 || latitude > 90)
        latitude = null;
    if (longitude === null || longitude < -180 || longitude > 180)
        longitude = null;
    if (latitude === null || longitude === null) {
        latitude = null;
        longitude = null;
    }

    let skipped = _string(notifications.skipped_prayer_key, "");
    if (!/^\d{4}-\d{2}-\d{2}:(fajr|dhuhr|jumuah|asr|maghrib|isha)$/.test(skipped))
        skipped = "";

    let preMinutes = _int(notifications.pre_minutes, defaults.notifications.pre_minutes, 0, 120);
    if (PRE_REMINDER_OPTIONS.indexOf(preMinutes) < 0)
        preMinutes = defaults.notifications.pre_minutes;

    const result = {
        version: 1,
        enabled: _bool(src.enabled, defaults.enabled),
        location: {
            mode: _inList(location.mode, ["manual", "auto"], "manual"),
            latitude: latitude,
            longitude: longitude,
            label: _string(location.label, "").slice(0, 80),
            timezone: _string(location.timezone, "").trim().slice(0, 80)
        },
        method: _inList(_string(src.method, "mwl"), METHOD_IDS, "mwl"),
        madhab: _inList(_string(src.madhab, "standard"), MADHAB_IDS, "standard"),
        high_latitude_rule: _inList(_string(src.high_latitude_rule, "middle_of_night"), HIGH_LATITUDE_IDS, "middle_of_night"),
        adjustments: {},
        iqamah: {
            enabled: _bool(iqamah.enabled, defaults.iqamah.enabled),
            fajr: _int(iqamah.fajr, defaults.iqamah.fajr, 0, 180),
            dhuhr: _int(iqamah.dhuhr, defaults.iqamah.dhuhr, 0, 180),
            asr: _int(iqamah.asr, defaults.iqamah.asr, 0, 180),
            maghrib: _int(iqamah.maghrib, defaults.iqamah.maghrib, 0, 180),
            isha: _int(iqamah.isha, defaults.iqamah.isha, 0, 180),
            jumuah: _int(iqamah.jumuah, defaults.iqamah.jumuah, 0, 180)
        },
        jumuah: {
            offset_minutes: _int(jumuah.offset_minutes, 0, -60, 60)
        },
        display: {
            time_format: _inList(display.time_format, TIME_FORMAT_IDS, "system"),
            show_sunrise: _bool(display.show_sunrise, true),
            show_seconds: _bool(display.show_seconds, true),
            show_hijri: _bool(display.show_hijri, true),
            hijri_adjust_days: _int(display.hijri_adjust_days, 0, -2, 2)
        },
        notifications: {
            enabled: _bool(notifications.enabled, defaults.notifications.enabled),
            pre_minutes: preMinutes,
            skipped_prayer_key: skipped
        }
    };
    for (const key of PRAYER_KEYS)
        result.adjustments[key] = _int(adjustments[key], 0, -60, 60);
    return result;
}

function parseSchedule(raw) {
    let data = raw;
    if (typeof raw === "string") {
        try {
            data = JSON.parse(raw);
        } catch (e) {
            return { ok: false, error: "invalid JSON" };
        }
    }
    if (!data || typeof data !== "object" || !Array.isArray(data.days) || data.days.length === 0)
        return { ok: false, error: "invalid schedule" };
    for (const day of data.days) {
        if (!day || typeof day.date !== "string" || !day.times || typeof day.times !== "object")
            return { ok: false, error: "invalid schedule day" };
        for (const key of PRAYER_KEYS) {
            const entry = day.times[key];
            if (!entry || typeof entry !== "object")
                return { ok: false, error: "missing " + key };
            if (entry.epoch_ms !== null && typeof entry.epoch_ms !== "number")
                return { ok: false, error: "invalid " + key };
        }
    }
    return { ok: true, data: data };
}

function hasLocation(settings) {
    if (!settings || !settings.location)
        return false;
    const lat = settings.location.latitude;
    const lon = settings.location.longitude;
    return typeof lat === "number" && isFinite(lat) && typeof lon === "number" && isFinite(lon);
}

function resolveUse12h(settings, systemTwelveHour) {
    const format = settings && settings.display ? settings.display.time_format : "system";
    if (format === "12")
        return true;
    if (format === "24")
        return false;
    return !!systemTwelveHour;
}

function _isoParts(iso) {
    const match = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?(?:\.\d+)?(Z|[+-]\d{2}:?\d{2})$/.exec(iso || "");
    if (!match)
        return null;
    let offsetMinutes = 0;
    if (match[7] !== "Z") {
        const sign = match[7][0] === "-" ? -1 : 1;
        const raw = match[7].replace(":", "");
        offsetMinutes = sign * (parseInt(raw.slice(1, 3), 10) * 60 + parseInt(raw.slice(3, 5), 10));
    }
    return {
        year: parseInt(match[1], 10),
        month: parseInt(match[2], 10),
        day: parseInt(match[3], 10),
        hour: parseInt(match[4], 10),
        minute: parseInt(match[5], 10),
        second: match[6] ? parseInt(match[6], 10) : 0,
        offsetMinutes: offsetMinutes
    };
}

function formatClock(hour, minute, use12h) {
    hour = ((hour % 24) + 24) % 24;
    if (!use12h)
        return (hour < 10 ? "0" : "") + hour + ":" + (minute < 10 ? "0" : "") + minute;
    const suffix = hour < 12 ? "AM" : "PM";
    let h12 = hour % 12;
    if (h12 === 0)
        h12 = 12;
    return h12 + ":" + (minute < 10 ? "0" : "") + minute + " " + suffix;
}

function formatTimeFromIso(iso, use12h) {
    const parts = _isoParts(iso);
    if (!parts)
        return "--:--";
    return formatClock(parts.hour, parts.minute, use12h);
}

function addMinutesToIso(iso, minutes) {
    const parts = _isoParts(iso);
    if (!parts)
        return null;
    const utcMs = Date.UTC(parts.year, parts.month - 1, parts.day, parts.hour, parts.minute, parts.second)
        - parts.offsetMinutes * 60000 + minutes * 60000;
    const local = new Date(utcMs + parts.offsetMinutes * 60000);
    const year = local.getUTCFullYear();
    const month = local.getUTCMonth() + 1;
    const day = local.getUTCDate();
    const hour = local.getUTCHours();
    const minute = local.getUTCMinutes();
    const second = local.getUTCSeconds();
    const sign = parts.offsetMinutes < 0 ? "-" : "+";
    const abs = Math.abs(parts.offsetMinutes);
    const off = sign + (abs / 60 < 10 ? "0" : "") + Math.floor(abs / 60) + ":" + (abs % 60 < 10 ? "0" : "") + (abs % 60);
    const pad = (n, len) => String(n).padStart(len, "0");
    return `${pad(year, 4)}-${pad(month, 2)}-${pad(day, 2)}T${pad(hour, 2)}:${pad(minute, 2)}:${pad(second, 2)}${off}`;
}

function _jumuahEntry(day, settings) {
    const dhuhr = day.times.dhuhr;
    if (!dhuhr || dhuhr.iso === null)
        return { epoch_ms: null, iso: null, status: dhuhr ? dhuhr.status : "unavailable" };
    const offset = settings.jumuah ? Number(settings.jumuah.offset_minutes) || 0 : 0;
    return {
        epoch_ms: dhuhr.epoch_ms + offset * 60000,
        iso: offset ? addMinutesToIso(dhuhr.iso, offset) : dhuhr.iso,
        status: dhuhr.status
    };
}

function dayEvents(day, settings) {
    const events = [];
    const add = (key, entry, isPrayer) => {
        events.push({
            key: key,
            date: day.date,
            epoch_ms: entry && entry.epoch_ms !== undefined ? entry.epoch_ms : null,
            iso: entry ? entry.iso : null,
            status: entry ? entry.status : "unavailable",
            isPrayer: isPrayer
        });
    };
    add("fajr", day.times.fajr, true);
    add("sunrise", day.times.sunrise, false);
    if (day.is_friday)
        add("jumuah", _jumuahEntry(day, settings), true);
    else
        add("dhuhr", day.times.dhuhr, true);
    add("asr", day.times.asr, true);
    add("maghrib", day.times.maghrib, true);
    add("isha", day.times.isha, true);
    return events;
}

function allEvents(schedule, settings) {
    if (!schedule || !Array.isArray(schedule.days))
        return [];
    const events = [];
    for (const day of schedule.days)
        events.push.apply(events, dayEvents(day, settings));
    events.sort((a, b) => {
        if (a.epoch_ms === null)
            return 1;
        if (b.epoch_ms === null)
            return -1;
        return a.epoch_ms - b.epoch_ms;
    });
    return events;
}

function findNextPrayer(schedule, settings, nowMs) {
    const events = allEvents(schedule, settings);
    for (const event of events) {
        if (event.isPrayer && event.epoch_ms !== null && event.epoch_ms > nowMs)
            return event;
    }
    return null;
}

function findPreviousEvent(schedule, settings, nowMs) {
    const events = allEvents(schedule, settings);
    let previous = null;
    for (const event of events) {
        if (event.epoch_ms === null)
            continue;
        if (event.epoch_ms <= nowMs)
            previous = event;
        else
            break;
    }
    return previous;
}

function progressFraction(previous, next, nowMs) {
    if (!previous || !next || previous.epoch_ms === null || next.epoch_ms === null)
        return 0;
    const span = next.epoch_ms - previous.epoch_ms;
    if (span <= 0)
        return 0;
    const value = (nowMs - previous.epoch_ms) / span;
    return Math.max(0, Math.min(1, value));
}

function findToday(schedule) {
    if (!schedule || !Array.isArray(schedule.days) || schedule.days.length === 0)
        return null;
    if (schedule.today) {
        for (const day of schedule.days) {
            if (day.date === schedule.today)
                return day;
        }
    }
    return schedule.days[Math.min(1, schedule.days.length - 1)];
}

function buildRows(day, settings, nextPrayer, nowMs, use12h) {
    if (!day)
        return [];
    const rows = [];
    const add = (key, entry, extra) => {
        const epoch = entry ? entry.epoch_ms : null;
        const iso = entry ? entry.iso : null;
        const available = epoch !== null && iso !== null;
        const row = {
            key: key,
            date: day.date,
            epoch_ms: epoch,
            iso: iso,
            timeText: available ? formatTimeFromIso(iso, use12h) : "—",
            status: entry ? entry.status : "unavailable",
            available: available,
            passed: available && epoch <= nowMs,
            isNext: !!(nextPrayer && nextPrayer.key === key && nextPrayer.date === day.date),
            isSunrise: key === "sunrise",
            isJumuah: key === "jumuah",
            badge: key === "jumuah" ? "FRIDAY" : "",
            iqamahText: ""
        };
        Object.assign(row, extra || {});
        if (available && settings.iqamah && settings.iqamah.enabled) {
            const offset = Number(settings.iqamah[key]) || 0;
            if (offset > 0) {
                const iqamahIso = addMinutesToIso(iso, offset);
                row.iqamahText = iqamahIso ? formatTimeFromIso(iqamahIso, use12h) : "";
            }
        }
        rows.push(row);
    };
    add("fajr", day.times.fajr);
    if (!settings.display || settings.display.show_sunrise !== false)
        add("sunrise", day.times.sunrise);
    if (day.is_friday)
        add("jumuah", _jumuahEntry(day, settings));
    else
        add("dhuhr", day.times.dhuhr);
    add("asr", day.times.asr);
    add("maghrib", day.times.maghrib);
    add("isha", day.times.isha);
    return rows;
}

function formatCountdown(ms, showSeconds) {
    if (!isFinite(ms) || ms <= 0)
        return showSeconds === false ? "00:00" : "00:00:00";
    const totalSeconds = Math.floor(ms / 1000);
    const hours = Math.floor(totalSeconds / 3600);
    const minutes = Math.floor((totalSeconds % 3600) / 60);
    const seconds = totalSeconds % 60;
    const pad = n => (n < 10 ? "0" : "") + n;
    if (showSeconds === false)
        return pad(hours) + ":" + pad(minutes);
    return pad(hours) + ":" + pad(minutes) + ":" + pad(seconds);
}

function formatSignedCountdown(remainingMs, showSeconds) {
    if (!isFinite(remainingMs))
        return showSeconds === false ? "--:--" : "--:--:--";
    if (remainingMs === 0)
        return formatCountdown(0, showSeconds);
    const sign = remainingMs > 0 ? "-" : "+";
    return sign + formatCountdown(Math.abs(remainingMs), showSeconds);
}

function countdownParts(remainingMs, showSeconds) {
    const showSec = showSeconds !== false;
    if (!isFinite(remainingMs))
        return { sign: "", hours: "--", minutes: "--", seconds: showSec ? "--" : "", showSeconds: showSec };
    const abs = Math.abs(remainingMs);
    const totalSeconds = Math.floor(abs / 1000);
    const hours = Math.floor(totalSeconds / 3600);
    const minutes = Math.floor((totalSeconds % 3600) / 60);
    const seconds = totalSeconds % 60;
    const pad = n => (n < 10 ? "0" : "") + n;
    const sign = remainingMs > 0 ? "-" : remainingMs < 0 ? "+" : "";
    return {
        sign: sign,
        hours: pad(hours),
        minutes: pad(minutes),
        seconds: showSec ? pad(seconds) : "",
        showSeconds: showSec
    };
}

function countdownUrgent(remainingMs) {
    return isFinite(remainingMs) && Math.abs(remainingMs) <= 15 * 60 * 1000;
}

function skipKey(event) {
    if (!event)
        return "";
    return event.date + ":" + event.key;
}

function isSkipped(settings, event) {
    if (!event || !settings || !settings.notifications)
        return false;
    return settings.notifications.skipped_prayer_key === skipKey(event);
}

function notificationCandidates(schedule, settings, nowMs) {
    if (!settings || !settings.notifications || !settings.notifications.enabled)
        return [];
    const events = allEvents(schedule, settings);
    const preMinutes = Number(settings.notifications.pre_minutes) || 0;
    const out = [];
    for (const event of events) {
        if (!event.isPrayer || event.epoch_ms === null || event.epoch_ms <= nowMs)
            continue;
        if (isSkipped(settings, event))
            continue;
        if (preMinutes > 0) {
            const preEpoch = event.epoch_ms - preMinutes * 60000;
            if (preEpoch > nowMs)
                out.push({ kind: "pre", event: event, epoch_ms: preEpoch, minutes: preMinutes });
        }
        out.push({ kind: "adhan", event: event, epoch_ms: event.epoch_ms, minutes: 0 });
    }
    out.sort((a, b) => a.epoch_ms - b.epoch_ms);
    return out;
}

function nextNotification(schedule, settings, nowMs) {
    const candidates = notificationCandidates(schedule, settings, nowMs);
    return candidates.length ? candidates[0] : null;
}

function hijriText(day, settings, arabic) {
    if (!day || !day.hijri)
        return "";
    const hijri = day.hijri;
    const monthName = arabic && hijri.month_name_ar ? hijri.month_name_ar : hijri.month_name;
    const suffix = arabic ? "هـ" : "AH";
    return `${hijri.day} ${monthName} ${hijri.year} ${suffix}`;
}

function methodLabel(id) {
    return METHOD_LABELS[id] || METHOD_LABELS.mwl;
}

function prayerLabel(key) {
    const labels = {
        fajr: "Fajr",
        sunrise: "Sunrise",
        dhuhr: "Dhuhr",
        jumuah: "Jumu'ah",
        asr: "Asr",
        maghrib: "Maghrib",
        isha: "Isha"
    };
    return labels[key] || key;
}
