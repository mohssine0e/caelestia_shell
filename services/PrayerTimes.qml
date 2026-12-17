pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.services
import qs.utils
import "../utils/scripts/prayer.js" as Logic

Singleton {
    id: root

    readonly property string scriptPath: Quickshell.shellPath("scripts/prayer_times.py")
    readonly property string locationScriptPath: Quickshell.shellPath("scripts/prayer_location.py")
    readonly property string settingsPath: `${Paths.config}/prayer-times.json`

    property var settings: Logic.defaultSettings()
    property bool settingsLoaded: false
    property var schedule: null
    property bool computing: false
    property string error: ""
    property string locationError: ""
    property bool locating: false
    property double nowMs: Date.now()
    property bool tickActive: false
    property string lastUpdated: ""

    property string _lastSavedJson: ""
    property bool _pendingCompute: false
    property var _pendingNotification: null
    property bool _stoppingLocation: false

    readonly property bool enabled: settings.enabled
    readonly property bool locationEnabled: settings.location.enabled
    readonly property bool hasLocation: Logic.hasLocation(settings)
    readonly property bool use12h: Logic.resolveUse12h(settings, Units.twelveHourClock)

    readonly property var todayDay: Logic.findToday(schedule)
    readonly property var nextPrayer: schedule ? Logic.findNextPrayer(schedule, settings, nowMs) : null
    readonly property var previousEvent: schedule ? Logic.findPreviousEvent(schedule, settings, nowMs) : null
    readonly property real progress: Logic.progressFraction(previousEvent, nextPrayer, nowMs)
    // Stable list for the Repeater: passed/next state is derived per row from nowMs.
    readonly property var rows: todayDay ? Logic.buildRows(todayDay, settings, null, 0, use12h) : []

    readonly property string nextKey: nextPrayer ? nextPrayer.key : ""
    readonly property string nextDate: nextPrayer ? nextPrayer.date : ""
    readonly property string nextTimeText: nextPrayer ? Logic.formatTimeFromIso(nextPrayer.iso, use12h) : "--:--"
    readonly property string previousKey: previousEvent ? previousEvent.key : ""
    readonly property string previousTimeText: previousEvent ? Logic.formatTimeFromIso(previousEvent.iso, use12h) : ""
    readonly property double countdownRemainingMs: nextPrayer ? nextPrayer.epoch_ms - nowMs : NaN
    readonly property bool countdownUrgent: nextPrayer !== null && Logic.countdownUrgent(countdownRemainingMs)
    readonly property var countdownParts: Logic.countdownParts(countdownRemainingMs, settings.display.show_seconds)
    readonly property string countdownText: nextPrayer
        ? Logic.formatSignedCountdown(countdownRemainingMs, settings.display.show_seconds)
        : (settings.display.show_seconds === false ? "--:--" : "--:--:--")

    readonly property string dateText: {
        if (!todayDay)
            return "";
        const parts = todayDay.date.split("-").map(Number);
        if (parts.length !== 3)
            return todayDay.date;
        const d = new Date(parts[0], parts[1] - 1, parts[2]);
        return Tr.formatDateTime(d, "dddd, d MMMM yyyy");
    }

    readonly property bool isArabicLocale: String(Tr.locale.name || "").toLowerCase().indexOf("ar") === 0
    readonly property string hijriText: settings.display.show_hijri && todayDay
        ? Logic.hijriText(todayDay, settings, isArabicLocale)
        : ""

    readonly property string coordinatesText: hasLocation
        ? `${Number(settings.location.latitude).toFixed(2)}, ${Number(settings.location.longitude).toFixed(2)}`
        : ""
    readonly property string timezoneCity: {
        const tz = (schedule && schedule.timezone) || settings.location.timezone || "";
        const parts = String(tz).split("/");
        return parts.length > 0 ? parts[parts.length - 1].replace(/_/g, " ") : "";
    }
    readonly property string locationLabel: {
        if (settings.location.label && settings.location.label.length > 0)
            return settings.location.label;
        if (timezoneCity.length > 0)
            return timezoneCity;
        if (hasLocation)
            return coordinatesText;
        return Tr.tr("No location");
    }
    readonly property string methodLabel: Tr.tr(Logic.methodLabel(settings.method))
    readonly property string footerText: {
        const parts = [];
        if (coordinatesText.length > 0)
            parts.push(coordinatesText);
        if (locationLabel.length > 0 && locationLabel !== coordinatesText)
            parts.push(locationLabel);
        parts.push(methodLabel);
        return parts.join(" · ");
    }
    readonly property bool nextMuted: Logic.isSkipped(settings, nextPrayer)
    readonly property bool notificationsEnabled: settings.notifications.enabled
    readonly property bool stale: schedule !== null && error.length > 0
    readonly property bool ready: settingsLoaded && hasLocation && schedule !== null && !computing

    function setTickActive(active: bool): void {
        tickActive = active;
        if (active)
            nowMs = Date.now();
    }

    function refresh(): void {
        nowMs = Date.now();
        if (!hasLocation) {
            schedule = null;
            error = "";
            _rescheduleNotification();
            return;
        }
        _computeNow();
    }

    function _needsRecompute(path: string): bool {
        return path.indexOf("location.") === 0
            || path === "method"
            || path === "madhab"
            || path === "high_latitude_rule"
            || path.indexOf("adjustments.") === 0
            || path.indexOf("jumuah.") === 0
            || path === "display.hijri_adjust_days";
    }

    function setSetting(path: string, value: var): void {
        if (path === "location.enabled") {
            setLocationEnabled(!!value);
            return;
        }
        const next = JSON.parse(JSON.stringify(settings));
        const parts = String(path).split(".");
        let obj = next;
        for (let i = 0; i < parts.length - 1; i++) {
            if (!obj[parts[i]] || typeof obj[parts[i]] !== "object")
                obj[parts[i]] = {};
            obj = obj[parts[i]];
        }
        obj[parts[parts.length - 1]] = value;
        settings = Logic.normalizeSettings(next);
        saveTimer.restart();
        if (_needsRecompute(path)) {
            if (!hasLocation) {
                schedule = null;
                error = "";
            } else {
                computeDebounce.restart();
            }
        }
        _rescheduleNotification();
    }

    function setLocation(latitude: var, longitude: var, label: string, timezone: string, mode: string): void {
        const next = JSON.parse(JSON.stringify(settings));
        next.location.latitude = latitude === "" || latitude === null ? null : Number(latitude);
        next.location.longitude = longitude === "" || longitude === null ? null : Number(longitude);
        next.location.label = label || "";
        next.location.timezone = timezone || "";
        next.location.mode = mode || "manual";
        next.location.enabled = mode === "auto";
        settings = Logic.normalizeSettings(next);
        saveTimer.restart();
        if (mode !== "auto")
            _stopLocationWatcher();
        if (!hasLocation) {
            schedule = null;
            error = "";
        } else {
            computeDebounce.restart();
        }
        _rescheduleNotification();
    }

    function setCity(name: string): bool {
        const city = Logic.findCity(name);
        if (!city)
            return false;
        _stopLocationWatcher();
        const next = JSON.parse(JSON.stringify(settings));
        next.location.latitude = city.latitude;
        next.location.longitude = city.longitude;
        next.location.label = city.name;
        next.location.timezone = "Africa/Casablanca";
        next.location.mode = "manual";
        next.location.enabled = false;
        settings = Logic.normalizeSettings(next);
        saveTimer.restart();
        locationError = "";
        locating = false;
        computeDebounce.restart();
        _rescheduleNotification();
        return true;
    }

    function setLocationEnabled(enabled: bool): void {
        const next = JSON.parse(JSON.stringify(settings));
        next.location.enabled = !!enabled;
        next.location.mode = enabled ? "auto" : "manual";
        settings = Logic.normalizeSettings(next);
        saveTimer.restart();
        if (enabled) {
            _startLocationWatcher();
        } else {
            _stopLocationWatcher();
            locationError = "";
            locating = false;
        }
    }

    function useMyLocation(): void {
        setLocationEnabled(true);
    }

    function _startLocationWatcher(): void {
        if (locationProc.running)
            return;
        locating = true;
        locationError = "";
        locationProc.command = [
            "python3", locationScriptPath,
            "--watch",
            "--accuracy", "8",
            "--max-accuracy", "2000",
            "--timeout", "12"
        ];
        locationProc.running = true;
    }

    function _stopLocationWatcher(): void {
        if (locationProc.running) {
            _stoppingLocation = true;
            locationProc.running = false;
        }
        locating = false;
    }

    function _onLocationLine(line: string): void {
        const raw = String(line || "").trim();
        if (raw.length === 0)
            return;
        let parsed = null;
        try {
            parsed = JSON.parse(raw);
        } catch (e) {
            return;
        }
        if (!parsed || typeof parsed !== "object")
            return;
        if (parsed.error) {
            locating = false;
            if (parsed.error === "no_hardware_location")
                locationError = Tr.tr("No hardware location available. Select a city or enable WiFi/GPS location.");
            else if (parsed.error === "location_timeout")
                locationError = Tr.tr("Waiting for hardware location...");
            else
                locationError = String(parsed.message || "").length > 0 ? String(parsed.message) : Tr.tr("Could not get location");
            return;
        }
        const lat = Number(parsed.latitude);
        const lon = Number(parsed.longitude);
        if (!isFinite(lat) || !isFinite(lon) || lat < -90 || lat > 90 || lon < -180 || lon > 180)
            return;
        locationError = "";
        locating = false;
        const oldLat = settings.location.latitude;
        const oldLon = settings.location.longitude;
        const moved = oldLat === null || oldLon === null
            || Math.abs(lat - oldLat) > 0.0005 || Math.abs(lon - oldLon) > 0.0005;
        if (!moved)
            return;
        const next = JSON.parse(JSON.stringify(settings));
        next.location.latitude = lat;
        next.location.longitude = lon;
        next.location.label = "";
        next.location.timezone = "";
        next.location.mode = "auto";
        next.location.enabled = true;
        settings = Logic.normalizeSettings(next);
        saveTimer.restart();
        computeDebounce.restart();
        _rescheduleNotification();
    }

    function toggleNotifications(): void {
        setSetting("notifications.enabled", !settings.notifications.enabled);
    }

    function muteAll(): void {
        setSetting("notifications.enabled", false);
    }

    function unmuteAll(): void {
        if (!settings.notifications.enabled)
            setSetting("notifications.enabled", true);
        if (settings.notifications.skipped_prayer_key)
            setSetting("notifications.skipped_prayer_key", "");
    }

    function muteNextPrayer(): void {
        if (!nextPrayer)
            return;
        setSetting("notifications.skipped_prayer_key", Logic.skipKey(nextPrayer));
    }

    function unmuteNextPrayer(): void {
        if (settings.notifications.skipped_prayer_key)
            setSetting("notifications.skipped_prayer_key", "");
    }

    function _loadSettings(): void {
        if (!settingsFile)
            return;
        const raw = settingsFile.text();
        if (raw === _lastSavedJson && settingsLoaded)
            return;
        if (!raw || raw.trim().length === 0) {
            settings = Logic.defaultSettings();
        } else {
            try {
                const parsed = JSON.parse(raw);
                settings = Logic.normalizeSettings(parsed);
            } catch (e) {
                Quickshell.execDetached(["cp", settingsPath, `${settingsPath}.bak`]);
                settings = Logic.defaultSettings();
            }
        }
        _lastSavedJson = raw;
        settingsLoaded = true;
        _afterSettingsReady();
    }

    function _afterSettingsReady(): void {
        if (settings.location.enabled)
            _startLocationWatcher();
        if (hasLocation)
            _computeNow();
        else
            _rescheduleNotification();
        _scheduleRollover();
    }

    function _saveSettings(): void {
        const json = JSON.stringify(settings, null, 2);
        _lastSavedJson = json;
        try {
            settingsFile.setText(json);
        } catch (e) {
            error = Tr.tr("Could not save settings");
        }
    }

    function _computeNow(): void {
        if (!hasLocation) {
            schedule = null;
            error = "";
            computing = false;
            return;
        }
        if (computeProc.running) {
            _pendingCompute = true;
            return;
        }
        _pendingCompute = false;
        computing = true;
        error = "";
        const s = settings;
        computeProc.command = [
            "python3", scriptPath,
            "--lat", String(s.location.latitude),
            "--lon", String(s.location.longitude),
            "--tz", s.location.timezone || "",
            "--method", s.method,
            "--madhab", s.madhab,
            "--high-lat", s.high_latitude_rule,
            "--adjust", JSON.stringify(s.adjustments),
            "--days", "3",
            "--start-offset", "-1",
            "--hijri-adjust", String(s.display.hijri_adjust_days)
        ];
        computeProc.running = true;
    }

    function _onComputeFinished(code: int): void {
        computing = false;
        if (code !== 0) {
            const msg = String(computeErr.text || "").trim();
            error = msg.length > 0 ? msg : Tr.tr("Could not calculate prayer times");
        } else {
            const parsed = Logic.parseSchedule(computeOut.text);
            if (!parsed.ok) {
                error = Tr.tr("Invalid prayer time data");
            } else {
                error = "";
                schedule = parsed.data;
                lastUpdated = new Date().toISOString();
                _cleanupSkipped();
            }
        }
        if (_pendingCompute && hasLocation) {
            _pendingCompute = false;
            _computeNow();
        } else {
            _rescheduleNotification();
        }
    }

    function _cleanupSkipped(): void {
        const key = settings.notifications.skipped_prayer_key;
        if (!key || !schedule || !schedule.today)
            return;
        const datePart = key.split(":")[0];
        if (datePart < schedule.today) {
            const next = JSON.parse(JSON.stringify(settings));
            next.notifications.skipped_prayer_key = "";
            settings = Logic.normalizeSettings(next);
            saveTimer.restart();
        }
    }

    function _scheduleRollover(): void {
        const now = new Date();
        const next = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 0, 0, 5);
        rolloverTimer.interval = Math.max(1000, next.getTime() - now.getTime());
        rolloverTimer.restart();
    }

    function _rescheduleNotification(): void {
        if (!schedule || !settings.notifications.enabled) {
            _pendingNotification = null;
            notifyTimer.stop();
            return;
        }
        const candidate = Logic.nextNotification(schedule, settings, Date.now());
        _pendingNotification = candidate;
        if (!candidate) {
            notifyTimer.stop();
            return;
        }
        const delay = Math.max(0, candidate.epoch_ms - Date.now());
        notifyTimer.interval = Math.min(delay, 2147483647);
        notifyTimer.restart();
    }

    function _onNotifyTimer(): void {
        const candidate = _pendingNotification;
        if (!candidate) {
            _rescheduleNotification();
            return;
        }
        const now = Date.now();
        if (now < candidate.epoch_ms) {
            notifyTimer.interval = Math.max(1, candidate.epoch_ms - now);
            notifyTimer.restart();
            return;
        }
        if (!settings.notifications.enabled || Logic.isSkipped(settings, candidate.event)) {
            _rescheduleNotification();
            return;
        }
        // Suppress stale notifications after suspend/sleep.
        if (now - candidate.epoch_ms > 5 * 60 * 1000) {
            _rescheduleNotification();
            return;
        }
        const name = Tr.tr(Logic.prayerLabel(candidate.event.key));
        const time = Logic.formatTimeFromIso(candidate.event.iso, use12h);
        if (candidate.kind === "pre") {
            const title = Tr.tr("%1 in %2 minutes").arg(name).arg(candidate.minutes);
            const body = Tr.tr("at %1").arg(time);
            Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "normal", title, body]);
        } else {
            Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "normal", name, time]);
        }
        _pendingNotification = null;
        Qt.callLater(() => root._rescheduleNotification());
    }

    Component.onCompleted: {
        nowMs = Date.now();
        _scheduleRollover();
    }

    Timer {
        id: tickTimer
        interval: 1000
        repeat: true
        running: root.tickActive
        onTriggered: root.nowMs = Date.now()
    }

    Timer {
        id: saveTimer
        interval: 250
        repeat: false
        onTriggered: root._saveSettings()
    }

    Timer {
        id: computeDebounce
        interval: 150
        repeat: false
        onTriggered: root._computeNow()
    }

    Timer {
        id: rolloverTimer
        repeat: false
        onTriggered: {
            root.refresh();
            root._scheduleRollover();
        }
    }

    Timer {
        id: notifyTimer
        repeat: false
        onTriggered: root._onNotifyTimer()
    }

    FileView {
        id: settingsFile
        printErrors: false
        path: root.settingsPath
        onLoaded: root._loadSettings()
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.settings = Logic.defaultSettings();
                root.settingsLoaded = true;
                root._afterSettingsReady();
            } else {
                root.settingsLoaded = true;
                root.error = Tr.tr("Could not load settings");
                root._afterSettingsReady();
            }
        }
        onSaveFailed: err => {
            root.error = Tr.tr("Could not save settings");
        }
    }

    Process {
        id: computeProc
        stdout: StdioCollector {
            id: computeOut
        }
        stderr: StdioCollector {
            id: computeErr
        }
        onExited: code => Qt.callLater(() => root._onComputeFinished(code))
    }

    Process {
        id: locationProc
        stdout: SplitParser {
            onRead: data => root._onLocationLine(data)
        }
        stderr: StdioCollector {
            id: locationErr
        }
        onExited: code => Qt.callLater(() => {
            root.locating = false;
            if (root._stoppingLocation) {
                root._stoppingLocation = false;
                return;
            }
            if (code !== 0) {
                const msg = String(locationErr.text || "").trim();
                root.locationError = msg.length > 0 ? msg : Tr.tr("Could not get location");
            }
        })
    }
}
