import QtQuick
import QtTest

TestCase {
    id: tc
    name: "FocusTimer"
    property var timer

    function init() {
        const c = Qt.createComponent(Qt.resolvedUrl("../generated/services/FocusTimerUnderTest.qml"));
        verify(c.status === Component.Ready, c.errorString());
        timer = c.createObject(tc);
        verify(timer !== null);
    }

    function cleanup() {
        if (timer) timer.destroy();
        timer = null;
    }

    function test_legacyStopwatchAndRepeatedRestart() {
        const now = Date.now();
        timer._restoreSession({version: 1, mode: "stopwatch", isRunning: true,
            stopwatchAccumulated: 2300, savedAt: now - 5000, linkedTaskId: "old"}, now);
        compare(timer.elapsedMillis, 7300);
        compare(timer.formattedTime, "00:07");
        const file = timer.data.find(obj => obj.path === timer.sessionPath);
        const migrated = JSON.parse(file.contents);
        compare(migrated.version, 2);
        compare(migrated.elapsedMillis, 7300);
        verify(!("linkedTaskId" in migrated));
        const saved = timer._sessionData(now + 4000);
        verify(!("linkedTaskId" in saved));
        compare(saved.elapsedMillis, 11300);
        timer._restoreSession(saved, now + 6000);
        compare(timer.elapsedMillis, 13300);
        compare(timer._elapsedAt(now + 7000), 14300);
    }

    function test_pausedStopwatchStaysFrozen() {
        timer._restoreSession({version: 2, mode: "stopwatch", isRunning: false,
            elapsedMillis: 63456, savedAt: 1000}, 50000);
        compare(timer._elapsedAt(90000), 63456);
        compare(timer.formattedTime, "01:03");
        timer.start();
        const origin = timer._stopwatchStart;
        timer.start();
        compare(timer._stopwatchStart, origin);
        timer.pause();
        verify(timer.elapsedMillis >= 63456);
        const file = timer.data.find(obj => obj.path === timer.sessionPath);
        const saved = JSON.parse(file.contents);
        compare(saved.elapsedMillis, timer.elapsedMillis);
        verify(!saved.isRunning);
        timer.reset();
        compare(timer.elapsedMillis, 0);
    }

    function test_hiddenStopwatchDoesNotTick() {
        timer.setPreset("stopwatch", 0);
        timer.start();
        const sweep = timer.data.find(obj => obj.interval === 33);
        verify(!sweep.running);
        timer._stopwatchStart -= 5000;
        timer.timerVisible = true;
        verify(sweep.running);
        tryVerify(() => timer.elapsedMillis >= 5000);
        timer.timerVisible = false;
        verify(!sweep.running);
        timer._stopwatchStart -= 2000;
        timer.pause();
        verify(timer.elapsedMillis >= 7000);
    }

    function test_countdownRestoresAndChangesPhase() {
        const now = Date.now();
        timer._restoreSession({version: 1, mode: "work", isRunning: true,
            totalDurationSeconds: 2100, deadlineMs: now + 8100}, now);
        compare(timer.remainingSeconds, 9);
        verify(timer.isRunning);
        timer._reconcileCountdown(now + 8100);
        compare(timer.notifications, 1);
        compare(timer.mode, "break");
        compare(timer.remainingSeconds, 300);
        verify(!timer.isRunning);
        timer.start();
        timer._reconcileCountdown(timer._deadlineMs);
        compare(timer.mode, "work");
        compare(timer.remainingSeconds, 2100);
        compare(timer.notifications, 2);
    }

    function test_partialSecondUsesOriginalDeadline() {
        const now = Date.now();
        timer._restoreSession({version: 2, mode: "break", isRunning: true, deadlineMs: now + 80}, now);
        compare(timer.remainingSeconds, 1);
        tryCompare(timer, "isRunning", false, 800);
        compare(timer.notifications, 1);
        compare(timer.mode, "work");
    }

    function test_expiredCountdownRestoresSilently() {
        timer._restoreSession({version: 2, mode: "work", isRunning: true, deadlineMs: 1200}, 5000);
        verify(!timer.isRunning);
        compare(timer.remainingSeconds, 0);
        compare(timer.notifications, 0);
    }
}
