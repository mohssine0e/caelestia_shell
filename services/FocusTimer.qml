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

    // ── Stopwatch elapsed counter ────────────────────────────────
    property int elapsedSeconds: 0
    property int elapsedMillis: 0
    property double _stopwatchStart: 0
    property double _stopwatchAccumulated: 0

    // ── Linked Task Context ──────────────────────────────────────
    property string linkedTaskId: ""
    property string linkedTaskTitle: ""
    property int taskTotalMinutes: 0
    property int taskRemainingSeconds: 0
    property int phaseMinutes: 35

    // ── Deadline & persisted session ─────────────────────────────
    property double _deadlineMs: 0
    property double _lastAccountedMs: 0
    property bool _restoringSession: false
    readonly property string sessionPath: `${Paths.state}/timer_session.json`

    function formatDuration(totalMins: int): string {
        if (totalMins <= 0) return "0m";
        const h = Math.floor(totalMins / 60);
        const m = totalMins % 60;
        if (h > 0 && m > 0) return `${h}h${m}mn`;
        if (h > 0) return `${h}h`;
        return `${m}mn`;
    }

    readonly property string taskPhaseString: {
        if (!linkedTaskId || taskTotalMinutes <= 0) return "";
        const currentPhaseMins = Math.min(phaseMinutes, Math.ceil(totalDurationSeconds / 60));
        const totalStr = formatDuration(taskTotalMinutes);
        return `${currentPhaseMins}m/${totalStr}`;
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

    // ── Countdown reconciliation (deadline-based, works after suspend) ──
    function _accountElapsed(nowMs) {
        // Task effort is only recorded during work/custom work phases.
        if (root.mode !== "work" && root.mode !== "custom") {
            root._lastAccountedMs = nowMs
            return
        }
        if (root._lastAccountedMs <= 0) {
            root._lastAccountedMs = nowMs
            return
        }
        const elapsedMs = nowMs - root._lastAccountedMs
        if (elapsedMs < 1000) return
        const elapsedSec = Math.floor(elapsedMs / 1000)
        root._lastAccountedMs += elapsedSec * 1000
        if (root.linkedTaskId.length > 0 && root.taskRemainingSeconds > 0)
            root.taskRemainingSeconds = Math.max(0, root.taskRemainingSeconds - elapsedSec)
    }

    function _reconcileCountdown(nowMs) {
        if (root.mode === "stopwatch" || !root.isRunning) return
        const now = nowMs || Date.now()
        root._accountElapsed(now)
        if (root._deadlineMs <= 0)
            root._deadlineMs = now + root.remainingSeconds * 1000
        const remaining = Math.max(0, Math.ceil((root._deadlineMs - now) / 1000))
        if (remaining !== root.remainingSeconds)
            root.remainingSeconds = remaining
        if (remaining <= 0) {
            root._deadlineMs = 0
            root.isRunning = false
            root.onTimerFinished()
        }
    }

    Timer {
        id: ticker
        interval: 250
        repeat: true
        running: root.isRunning && root.mode !== "stopwatch"
        onTriggered: root._reconcileCountdown(Date.now())
    }

    // ── High-frequency Ticker (Stopwatch, ~30 FPS) ───────────────
    Timer {
        id: stopwatchTicker
        interval: 33
        repeat: true
        running: root.isRunning && root.mode === "stopwatch"
        onTriggered: {
            const now = Date.now();
            root.elapsedMillis = Math.floor(root._stopwatchAccumulated + (now - root._stopwatchStart));
            root.elapsedSeconds = Math.floor(root.elapsedMillis / 1000);
        }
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

    Component.onCompleted: {
        checkDayRollover();
        root._loadObjectives();
    }

    Component.onDestruction: {
        if (_dndManagedByTimer && PersistentState.doNotDisturb) {
            PersistentState.doNotDisturb = false;
        }
    }

    function onTimerFinished(): void {
        checkDayRollover();

        // Play audio chime and wake display
        playChime();

        if (root.mode === "work" || root.mode === "custom") {
            root.sessionsToday += 1;
            root.pomodorosInCycle += 1;

            if (root.linkedTaskId.length > 0 && root.taskRemainingSeconds > 0) {
                const remMins = Math.ceil(root.taskRemainingSeconds / 60);
                const title = Tr.tr("Phase Complete!");
                const msg = Tr.tr("%1m phase done for %2 (%3 left). Take a 5m break!").arg(root.phaseMinutes).arg(root.linkedTaskTitle).arg(root.formatDuration(remMins));
                Toaster.toast(title, msg, "check_circle");
                Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Focus Timer", "-i", "alarm", title, msg]);
                setPreset("break", 5);
            } else if (root.linkedTaskId.length > 0) {
                const title = Tr.tr("Task Completed!");
                const msg = Tr.tr("All phases finished for: %1!").arg(root.linkedTaskTitle);
                Toaster.toast(title, msg, "check_circle");
                Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Focus Timer", "-i", "alarm", title, msg]);
                root.clearLinkedTask();
                setPreset("work", 35);
            } else {
                const title = Tr.tr("Focus Session Complete!");
                const msg = Tr.tr("Great job! Take a 5m break.");
                Toaster.toast(title, msg, "check_circle");
                Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Focus Timer", "-i", "alarm", title, msg]);
                setPreset("break", 5);
            }
        } else {
            // Break finished
            if (root.linkedTaskId.length > 0 && root.taskRemainingSeconds > 0) {
                const nextPhaseMins = Math.min(root.phaseMinutes, Math.ceil(root.taskRemainingSeconds / 60));
                root.mode = "work";
                root.totalDurationSeconds = nextPhaseMins * 60;
                root.remainingSeconds = root.totalDurationSeconds;
                root.isRunning = false;

                const title = Tr.tr("Break Finished!");
                const msg = Tr.tr("Ready for the next %1m phase on %2?").arg(nextPhaseMins).arg(root.linkedTaskTitle);
                Toaster.toast(title, msg, "coffee");
                Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Focus Timer", "-i", "alarm", title, msg]);
            } else {
                const title = Tr.tr("Break Finished!");
                const msg = Tr.tr("Ready to start your next focus session?");
                Toaster.toast(title, msg, "coffee");
                Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Focus Timer", "-i", "alarm", title, msg]);
                setPreset("work", 35);
            }
        }
        root._saveSession();
    }

    // ── Public Controls ──────────────────────────────────────────
    function start(): void {
        if (mode === "stopwatch") {
            _stopwatchStart = Date.now();
        } else {
            if (remainingSeconds <= 0) reset();
            _deadlineMs = Date.now() + remainingSeconds * 1000;
            _lastAccountedMs = Date.now();
        }
        isRunning = true;
        root._saveSession();
    }

    function pause(): void {
        if (mode === "stopwatch" && isRunning) {
            _stopwatchAccumulated += (Date.now() - _stopwatchStart);
            elapsedMillis = Math.floor(_stopwatchAccumulated);
            elapsedSeconds = Math.floor(elapsedMillis / 1000);
        } else if (isRunning && mode !== "stopwatch") {
            const now = Date.now();
            _accountElapsed(now);
            remainingSeconds = Math.max(0, Math.ceil((_deadlineMs - now) / 1000));
            _deadlineMs = 0;
            if (remainingSeconds <= 0) {
                isRunning = false;
                root.onTimerFinished();
                root._saveSession();
                return;
            }
        }
        isRunning = false;
        root._saveSession();
    }

    function toggle(): void {
        if (isRunning) pause();
        else start();
    }

    function reset(): void {
        isRunning = false;
        _deadlineMs = 0;
        _lastAccountedMs = 0;
        if (mode === "stopwatch") {
            _stopwatchStart = 0;
            _stopwatchAccumulated = 0;
            elapsedMillis = 0;
            elapsedSeconds = 0;
        } else if (mode === "work" || mode === "custom") {
            if (linkedTaskId.length > 0 && taskRemainingSeconds > 0) {
                const phaseMins = Math.min(phaseMinutes, Math.ceil(taskRemainingSeconds / 60));
                totalDurationSeconds = phaseMins * 60;
                remainingSeconds = totalDurationSeconds;
            } else {
                setPreset("work", 35);
            }
        } else if (mode === "break" || mode === "shortBreak" || mode === "longBreak") {
            setPreset("break", 5);
        } else {
            remainingSeconds = totalDurationSeconds;
        }
        root._saveSession();
    }

    function setPreset(newMode: string, minutes: int): void {
        isRunning = false;
        _deadlineMs = 0;
        _lastAccountedMs = 0;
        mode = newMode;
        if (newMode === "stopwatch") {
            _stopwatchStart = 0;
            _stopwatchAccumulated = 0;
            elapsedMillis = 0;
            elapsedSeconds = 0;
            totalDurationSeconds = 0;
            remainingSeconds = 0;
        } else {
            totalDurationSeconds = Math.max(1, minutes) * 60;
            remainingSeconds = totalDurationSeconds;
        }
        root._saveSession();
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
        if (isRunning && mode !== "stopwatch")
            _deadlineMs = Date.now() + remainingSeconds * 1000;
        root._saveSession();
    }

    function startForTask(taskId: string, title: string, minutes: int): void {
        linkedTaskId = taskId ?? "";
        linkedTaskTitle = title ?? "";
        const dur = (minutes && minutes > 0) ? minutes : 35;
        taskTotalMinutes = dur;
        taskRemainingSeconds = dur * 60;

        // Split into 35m work phases
        const phaseMins = Math.min(phaseMinutes, dur);
        mode = "work";
        totalDurationSeconds = phaseMins * 60;
        remainingSeconds = totalDurationSeconds;
        _deadlineMs = Date.now() + remainingSeconds * 1000;
        _lastAccountedMs = Date.now();
        isRunning = true;
        root._saveSession();
    }

    function clearLinkedTask(): void {
        linkedTaskId = "";
        linkedTaskTitle = "";
        taskTotalMinutes = 0;
        taskRemainingSeconds = 0;
        root._saveSession();
    }

    // ── Minimal Timer Objectives ─────────────────────────────────
    property var objectives: []

    function addObjective(text: string): void {
        const trimmed = (text || "").trim();
        if (!trimmed) return;
        const list = (objectives || []).slice();
        list.push({
            id: Date.now().toString() + "_" + Math.floor(Math.random() * 1000),
            text: trimmed
        });
        objectives = list;
        _saveObjectives();
    }

    function removeObjective(idOrIndex: var): void {
        const list = (objectives || []).slice();
        let idx = -1;
        if (typeof idOrIndex === "number") {
            idx = idOrIndex;
        } else {
            idx = list.findIndex(item => item && item.id === idOrIndex);
        }
        if (idx >= 0 && idx < list.length) {
            list.splice(idx, 1);
            objectives = list;
            _saveObjectives();
        }
    }

    function _loadObjectives(): void {
        if (!objectivesFile) return;
        try {
            const raw = objectivesFile.text();
            if (raw && raw.trim().length > 0) {
                const parsed = JSON.parse(raw);
                if (Array.isArray(parsed)) {
                    objectives = parsed;
                }
            }
        } catch (e) {
            // fallback gracefully
        }
    }

    function _saveObjectives(): void {
        if (!objectivesFile) return;
        try {
            objectivesFile.setText(JSON.stringify(objectives, null, 2));
        } catch (e) {
            // fallback gracefully
        }
    }

    FileView {
        id: objectivesFile
        path: `${Paths.state}/timer_objectives.json`
        printErrors: false
        onLoaded: root._loadObjectives()
    }

    // ── Persisted session (versioned, written on transitions only) ──
    function _sessionData() {
        return {
            version: 1,
            savedAt: Date.now(),
            isRunning: root.isRunning,
            mode: root.mode,
            remainingSeconds: root.remainingSeconds,
            totalDurationSeconds: root.totalDurationSeconds,
            deadlineMs: root.isRunning ? root._deadlineMs : 0,
            stopwatchAccumulated: root._stopwatchAccumulated,
            elapsedMillis: root.elapsedMillis,
            elapsedSeconds: root.elapsedSeconds,
            linkedTaskId: root.linkedTaskId,
            linkedTaskTitle: root.linkedTaskTitle,
            taskTotalMinutes: root.taskTotalMinutes,
            taskRemainingSeconds: root.taskRemainingSeconds,
            phaseMinutes: root.phaseMinutes,
            sessionsToday: root.sessionsToday,
            sessionDate: root.sessionDate,
            pomodorosInCycle: root.pomodorosInCycle
        }
    }

    function _saveSession() {
        if (root._restoringSession || !sessionStorage) return
        sessionStorage.setText(JSON.stringify(root._sessionData(), null, 2))
    }

    function _restoreSession() {
        if (!sessionStorage) return
        const raw = sessionStorage.text()
        if (!raw || raw.trim().length === 0) return
        let data
        try {
            data = JSON.parse(raw)
        } catch (e) {
            return
        }
        if (!data || data.version !== 1) return
        root._restoringSession = true
        try {
            const now = Date.now()
            if (["work", "custom", "break", "shortBreak", "longBreak", "stopwatch"].indexOf(data.mode) !== -1)
                root.mode = data.mode
            root.totalDurationSeconds = Math.max(0, Number(data.totalDurationSeconds) || 0)
            root.phaseMinutes = Math.max(1, Number(data.phaseMinutes) || root.phaseMinutes)
            root.linkedTaskId = String(data.linkedTaskId || "")
            root.linkedTaskTitle = String(data.linkedTaskTitle || "")
            root.taskTotalMinutes = Math.max(0, Number(data.taskTotalMinutes) || 0)
            root.taskRemainingSeconds = Math.max(0, Number(data.taskRemainingSeconds) || 0)
            root.sessionsToday = Math.max(0, Number(data.sessionsToday) || 0)
            root.sessionDate = String(data.sessionDate || "")
            root.pomodorosInCycle = Math.max(0, Number(data.pomodorosInCycle) || 0)
            if (root.mode === "stopwatch") {
                root._stopwatchAccumulated = Math.max(0, Number(data.stopwatchAccumulated) || 0)
                root.elapsedMillis = Math.floor(root._stopwatchAccumulated)
                root.elapsedSeconds = Math.floor(root.elapsedMillis / 1000)
                root.remainingSeconds = 0
                if (data.isRunning) {
                    root._stopwatchStart = now
                    root.isRunning = true
                } else {
                    root.isRunning = false
                }
            } else {
                const savedRemaining = Math.max(0, Number(data.remainingSeconds) || 0)
                const deadline = Number(data.deadlineMs) || 0
                if (data.isRunning && deadline > now) {
                    root._deadlineMs = deadline
                    root._lastAccountedMs = now
                    root.remainingSeconds = Math.max(0, Math.ceil((deadline - now) / 1000))
                    root.isRunning = true
                } else if (data.isRunning && deadline > 0) {
                    // The deadline passed while the shell was closed: stay finished, no chime.
                    root._deadlineMs = 0
                    root._lastAccountedMs = 0
                    root.remainingSeconds = 0
                    root.isRunning = false
                } else {
                    root._deadlineMs = 0
                    root._lastAccountedMs = 0
                    root.remainingSeconds = savedRemaining
                    root.isRunning = false
                }
            }
        } finally {
            root._restoringSession = false
        }
    }

    FileView {
        id: sessionStorage
        path: root.sessionPath
        printErrors: false
        onLoaded: root._restoreSession()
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
