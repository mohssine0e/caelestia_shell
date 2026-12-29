import QtQuick
import QtTest
import "../../utils/scripts/notifications.js" as Policy

TestCase {
    name: "NotificationPolicy"

    function message(body, app = "Chat") {
        return { appName: app, urgency: 1, summary: "Update", body, progress: -1 };
    }

    function test_burstAndRepeatWindows() {
        const recent = new Map();
        const paused = new Map();
        const offer = (body, at, app) => Policy.offer(recent, paused, message(body, app), 2, at);
        verify(offer("a", 0));
        verify(!offer("a", 500));
        verify(offer("b", 1000));
        verify(offer("c", 2000));
        verify(!offer("d", 9999, " CHAT "));
        verify(offer("d", 9999, "Mail"));
        verify(offer("d", 10000));
        verify(!offer("a", 29999));
        verify(offer("a", 30000));
    }

    function test_pauseAndCritical() {
        const recent = new Map();
        const paused = new Map([["chat", 1000]]);
        const n = message("hello");
        verify(!Policy.offer(recent, paused, n, 2, 999));
        n.urgency = 2;
        for (let i = 0; i < 5; ++i)
            verify(Policy.offer(recent, paused, n, 2, 999));
        n.urgency = 1;
        verify(Policy.offer(recent, paused, n, 2, 1000));
    }

    function test_previewKeepsNewestAndFullHistory() {
        const messages = [message("a"), message("b"), message("a"), message("c"), message("b")];
        const result = Policy.preview(messages, 2, 2);
        compare(result.rows.length, 2);
        verify(result.rows[0] === messages[0]);
        compare(result.repeats, [2, 2]);
        compare(messages.length, 5);
    }

    function test_noFoldingSpecialEvents() {
        for (const attrs of [{ urgency: 2 }, { resident: true }, { progress: 0 }, { hints: {value: 40} }]) {
            const n = Object.assign(message("same"), attrs);
            compare(Policy.preview([n, n], 2, 2).repeats, [1, 1]);
        }
    }

    function test_boundedAndClockRollback() {
        const recent = new Map();
        const paused = new Map();
        for (let i = 0; i < 100; ++i)
            verify(Policy.offer(recent, paused, message("same", "app" + i), 2, 500));
        verify(recent.size <= 64);
        verify(Policy.offer(recent, paused, message("same", "app99"), 2, 100));
    }
}
