pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import Caelestia.State
import qs.services
import qs.utils

Singleton {
    id: root

    // ── Timer State ──────────────────────────────────────────────
    property bool isRunning: false
    property int remainingSeconds: 35 * 60
    property int totalDurationSeconds: 35 * 60
    property string mode: "work" // "work" | "break" | "stopwatch" | "custom"

    // ── Focus / DND Auto-management ──────────────────────────────
    property bool _dndManagedByTimer: false

    function _syncFocusMode(): void {
        const shouldBeOn = root.isRunning && root.mode === "work";
        if (shouldBeOn) {
            root._dndManagedByTimer = true;
            if (!PersistentState.doNotDisturb) {
                PersistentState.doNotDisturb = true;
            }
        } else if (root._dndManagedByTimer) {
            root._dndManagedByTimer = false;
            if (PersistentState.doNotDisturb) {
                PersistentState.doNotDisturb = false;
            }
        }
    }

    onIsRunningChanged: _syncFocusMode()
    onModeChanged: _syncFocusMode()

    // A running stopwatch is anchored to wall time. The UI only samples it
    // while visible, and a paused stopwatch stores its exact elapsed value.
    property double elapsedMillis: 0
    readonly property double elapsedSeconds: Math.floor(elapsedMillis / 1000)
    property double _stopwatchStart: 0
    property double _deadlineMs: 0
    readonly property string sessionPath: `${Paths.state}/timer_session.json`

    function _elapsedAt(now: double): double {
        return mode === "stopwatch" && isRunning ? Math.max(0, now - _stopwatchStart) : elapsedMillis;
    }

    // ── Session counter (resets at midnight) ────────────────────
    property int sessionsToday: 0
    property string sessionDate: ""

    // ── Pomodoro Cycle Tracking ─────────────────────────────────
    property int pomodorosInCycle: 0

    function playChime(): void {
        // Wake display if blanked/DPMS off
        Hypr.dispatch("hl.dsp.dpms({ action = 'enable' })");

        const sound = "/usr/share/sounds/gnome/default/alarms/bouncing.oga";
        Quickshell.execDetached(["pw-play", "--volume", "0.5", sound]);
    }

    // ── Computed Progress ────────────────────────────────────────
    readonly property real progress: {
        if (mode === "stopwatch") {
            // Smooth continuous 60s sweep for stopwatch ring
            return ((elapsedMillis % 60000) / 60000.0);
        }
        return totalDurationSeconds > 0
            ? Math.max(0, Math.min(1, 1 - (remainingSeconds / totalDurationSeconds)))
            : 0;
    }

    readonly property string formattedSeconds: {
        const total = mode === "stopwatch" ? Math.max(0, elapsedSeconds) : Math.max(0, remainingSeconds);
        const hours = Math.floor(total / 3600);
        const mins  = Math.floor((total % 3600) / 60);
        const secs  = total % 60;

        const mm = (hours > 0 && mins < 10) ? "0" + mins : String(mins);
        const ss = secs < 10 ? "0" + secs : String(secs);

        if (hours > 0) return `${hours}:${mm}:${ss}`;
        return `${mm < 10 ? "0" + mm : mm}:${ss}`;
    }

    readonly property string formattedTime: formattedSeconds

    // Schedule only the next displayed second, accounting for partial seconds
    // on restore and correcting delayed events against the original deadline.
    function _reconcileCountdown(now: double): void {
        if (!isRunning || mode === "stopwatch") return;
        const ms = Math.max(0, _deadlineMs - now);
        remainingSeconds = Math.ceil(ms / 1000);
        if (ms === 0) {
            isRunning = false;
            _deadlineMs = 0;
            onTimerFinished();
        } else {
            ticker.interval = (ms - 1) % 1000 + 1;
            ticker.restart();
        }
    }

    Timer {
        id: ticker
        onTriggered: root._reconcileCountdown(Date.now())
    }

    Timer {
        interval: 33
        repeat: true
        triggeredOnStart: true
        running: root.isRunning && root.mode === "stopwatch" && ShellState.anyTimerVisible()
        onTriggered: root.elapsedMillis = root._elapsedAt(Date.now())
    }

    // ── Daily reset check ────────────────────────────────────────
    function checkDayRollover(): void {
        const today = new Date().toISOString().slice(0, 10);
        if (root.sessionDate !== today) {
            root.sessionDate = today;
            root.sessionsToday = 0;
            root.pomodorosInCycle = 0;
        }
    }

    Component.onCompleted: checkDayRollover()

    Component.onDestruction: {
        if (_dndManagedByTimer && PersistentState.doNotDisturb) {
            PersistentState.doNotDisturb = false;
        }
    }

    function onTimerFinished(): void {
        checkDayRollover();
        playChime();
        const worked = mode === "work" || mode === "custom";
        if (worked) {
            sessionsToday++;
            pomodorosInCycle++;
        }
        const title = worked ? Tr.tr("Focus Session Complete!") : Tr.tr("Break Finished!");
        const msg = worked ? Tr.tr("Great job! Take a 5m break.") : Tr.tr("Ready to start your next focus session?");
        Toaster.toast(title, msg, worked ? "check_circle" : "coffee");
        Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Focus Timer", "-i", "alarm", title, msg]);
        setPreset(worked ? "break" : "work", worked ? 5 : 35);
    }

    function start(): void {
        if (isRunning) return;
        const now = Date.now();
        if (mode === "stopwatch") {
            _stopwatchStart = now - elapsedMillis;
        } else {
            if (remainingSeconds <= 0) reset();
            _deadlineMs = now + remainingSeconds * 1000;
        }
        isRunning = true;
        if (mode !== "stopwatch") _reconcileCountdown(now);
        _saveSession();
    }

    function pause(): void {
        if (!isRunning) return;
        const now = Date.now();
        if (mode === "stopwatch") {
            elapsedMillis = _elapsedAt(now);
        } else {
            ticker.stop();
            remainingSeconds = Math.max(0, Math.ceil((_deadlineMs - now) / 1000));
            _deadlineMs = 0;
        }
        isRunning = false;
        if (mode !== "stopwatch" && remainingSeconds === 0)
            onTimerFinished();
        else
            _saveSession();
    }

    function toggle(): void {
        if (isRunning) pause();
        else start();
    }

    function reset(): void {
        if (mode === "stopwatch") setPreset("stopwatch", 0);
        else if (mode === "work" || mode === "custom") setPreset("work", 35);
        else setPreset("break", 5);
    }

    function setPreset(newMode: string, minutes: int): void {
        ticker.stop();
        isRunning = false;
        _deadlineMs = 0;
        _stopwatchStart = 0;
        elapsedMillis = 0;
        mode = newMode;
        totalDurationSeconds = newMode === "stopwatch" ? 0 : Math.max(1, minutes) * 60;
        remainingSeconds = totalDurationSeconds;
        _saveSession();
    }

    // ── Adjust current duration by ±N minutes ────────────────────
    function adjustMinutes(delta: int): void {
        if (!delta || mode === "stopwatch") return;

        const MIN_SECONDS = 60;
        const MAX_SECONDS = 240 * 60;

        let newTotal = totalDurationSeconds + delta * 60;
        newTotal = Math.max(MIN_SECONDS, Math.min(MAX_SECONDS, newTotal));

        let newRemaining = remainingSeconds + delta * 60;
        newRemaining = Math.max(0, Math.min(newTotal, newRemaining));

        totalDurationSeconds = newTotal;
        remainingSeconds = newRemaining;
        if (isRunning) {
            const now = Date.now();
            _deadlineMs = now + remainingSeconds * 1000;
            _reconcileCountdown(now);
            if (!isRunning) return;
        }
        _saveSession();
    }

    function _sessionData(now: double): var {
        return {
            version: 2,
            savedAt: now,
            isRunning, mode, remainingSeconds, totalDurationSeconds,
            deadlineMs: _deadlineMs,
            elapsedMillis: _elapsedAt(now),
            sessionsToday, sessionDate, pomodorosInCycle
        };
    }

    function _saveSession(): void {
        sessionStorage.setText(JSON.stringify(_sessionData(Date.now())));
    }

    function _restoreSession(data: var, now: double): void {
        if (!data || (data.version !== 1 && data.version !== 2)) return;
        if (!["work", "custom", "break", "shortBreak", "longBreak", "stopwatch"].includes(data.mode)) return;
        ticker.stop();
        mode = data.mode;
        totalDurationSeconds = Math.max(0, Number(data.totalDurationSeconds) || 0);
        sessionsToday = Math.max(0, Number(data.sessionsToday) || 0);
        sessionDate = String(data.sessionDate || "");
        pomodorosInCycle = Math.max(0, Number(data.pomodorosInCycle) || 0);
        checkDayRollover();
        if (mode === "stopwatch") {
            // v1 stored time accumulated before the latest press of Start.
            const saved = data.version === 1 ? data.stopwatchAccumulated ?? data.elapsedMillis : data.elapsedMillis;
            const sinceSave = data.isRunning && data.savedAt > 0 ? Math.max(0, now - data.savedAt) : 0;
            elapsedMillis = Math.max(0, Number(saved) || 0) + sinceSave;
            _stopwatchStart = now - elapsedMillis;
            remainingSeconds = 0;
            isRunning = !!data.isRunning;
        } else {
            const deadline = Number(data.deadlineMs) || 0;
            _deadlineMs = data.isRunning && deadline > now ? deadline : 0;
            remainingSeconds = data.isRunning ? Math.max(0, Math.ceil((deadline - now) / 1000))
                : Math.max(0, Number(data.remainingSeconds) || 0);
            isRunning = _deadlineMs > 0;
            if (isRunning) _reconcileCountdown(now);
        }
        // Rewrite old snapshots once, retaining progress and dropping obsolete fields.
        if (data.version === 1)
            sessionStorage.setText(JSON.stringify(_sessionData(now)));
    }

    FileView {
        id: sessionStorage
        path: root.sessionPath
        // Writes happen only on user actions and phase transitions. Finish
        // each small state change before a possible shell restart.
        atomicWrites: true
        blockWrites: true
        printErrors: false
        onLoaded: {
            let data;
            try { data = JSON.parse(text()); } catch (e) { return; }
            root._restoreSession(data, Date.now());
        }
    }

    IpcHandler {
        function toggle(): void { root.toggle(); }
        function start(): void { root.start(); }
        function pause(): void { root.pause(); }
        function reset(): void { root.reset(); }
        function isRunning(): bool { return root.isRunning; }
        function getMode(): string { return root.mode; }

        target: "timer"
    }
}
