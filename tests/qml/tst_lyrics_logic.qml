import QtQuick
import QtTest
import "../../utils/scripts/lyrics.js" as Logic

// Loads utils/scripts/lyrics.js in Qt's own JavaScript engine (the one the shell uses), so the
// helpers are checked there and not only under node.
// Run: QT_QPA_PLATFORM=offscreen qmltestrunner -input tests/qml
TestCase {
    name: "LyricsLogic"

    function test_parseLrcMultipleTimestampsAndOffset() {
        const r = Logic.parseLrc("[offset:+500]\n[00:12.00][01:30.50]Chorus\n[00:20.00]Verse");
        compare(r.offsetMs, 500);
        compare(r.lines.length, 3);
        compare(r.lines[0].time, 11.5);
        compare(r.lines[0].text, "Chorus");
        compare(r.lines[2].time, 90);
        compare(r.lines[2].text, "Chorus");
    }

    function test_instrumentalMarkers() {
        verify(!Logic.isInstrumentalMarker("Don't break my heart"));
        verify(!Logic.isInstrumentalMarker("Let me introduce myself"));
        verify(Logic.isInstrumentalMarker("[Instrumental]"));
        verify(Logic.isInstrumentalMarker("\u266A \u266A"));
        verify(Logic.isInstrumentalMarker("(Guitar Solo)"));
    }

    function test_indexAndOffset() {
        const lines = [
            {
                time: 5,
                text: "a"
            },
            {
                time: 10,
                text: "b"
            }
        ];
        compare(Logic.indexForTime(lines, 4.95, 0), 0);
        compare(Logic.indexForTime(lines, 5.5, 1), -1);
        compare(Logic.timeForIndex(lines, 1, 0.5), 10.5);
    }

    function test_scrollThroughRapidLines() {
        const lines = [{time: 0}, {time: 3}, {time: 3.2}, {time: 3.4}, {time: 8}];
        function at(t) {
            const cursor = Logic.scrollPhase(lines, Logic.indexAtTime(lines, t), t);
            return Math.floor(cursor) + Logic.rowProgress(cursor - Math.floor(cursor), 2);
        }
        compare(at(0), 0);
        compare(at(2.5), 0);
        verify(at(2.9) > 0 && at(2.9) < 1);
        compare(at(3.1), 1);
        compare(at(3.3), 2);
        compare(at(4), 3);
        compare(at(9), 4);
        let last = at(2.5);
        for (let ms = 2501; ms <= 3700; ++ms) {
            const current = at(ms / 1000);
            verify(current >= last && current - last < 0.1, "Scroll discontinuity at " + ms);
            last = current;
        }
        // Seeking back to a gap must not reuse the previous transition.
        compare(at(1), 0);
    }

    function test_staggeredScroll() {
        verify(Logic.rowProgress(0.5, 1) > Logic.rowProgress(0.5, 2));
        verify(Logic.rowProgress(0.5, 2) > Logic.rowProgress(0.5, 3));
        for (let slot = 0; slot < 4; ++slot) {
            compare(Logic.rowProgress(0, slot), 0);
            compare(Logic.rowProgress(1, slot), 1);
        }
    }

    function test_clockCorrectsJitterAndSeeks() {
        const now = Logic.advanceClock(10, 9.99, 0.016, 1);
        verify(now > 10 && now < 10.016);
        compare(Logic.advanceClock(10, 10.032, 0.016, 2), 10.032);
        compare(Logic.advanceClock(10, 45, 0.016, 1), 45);
        compare(Logic.advanceClock(45, 2, 0.016, 1), 2);
    }

    function test_effectsSleepAfterTheLastWord() {
        compare(Logic.effectsEnd([]), -Infinity);
        compare(Logic.effectsEnd([{time: 10, end: 10.2}]), 11.2);
        // A held note can keep glowing longer than a short word after it.
        compare(Logic.effectsEnd([{time: 1, end: 3}, {time: 3, end: 3.2}]), 6.5);
    }

    function test_overlayState() {
        const base = {
            hasPlayer: true,
            covered: false,
            playback: "playing",
            status: "synced",
            lines: [
                {
                    time: 1,
                    text: "a"
                }
            ],
            index: 0
        };
        compare(Logic.overlayState(base).mode, "lyrics");
        compare(Logic.overlayState(Object.assign({}, base, {
            playback: "stopped"
        })).mode, "hidden");
        compare(Logic.overlayState(Object.assign({}, base, {
            playback: "paused",
            pauseGrace: true
        })).mode, "lyrics");
        compare(Logic.overlayState(Object.assign({}, base, {
            playback: "paused",
            pauseGrace: false
        })).mode, "hidden");
        compare(Logic.overlayState(Object.assign({}, base, {
            status: "loading",
            loadingDelayPassed: true,
            playback: "paused",
            pauseGrace: true
        })).mode, "hidden");
        compare(Logic.overlayState(Object.assign({}, base, {
            status: "none"
        })).mode, "notes");
    }

    function test_arabic() {
        verify(Logic.isMostlyArabic([
            {
                text: "\u062d\u0628\u064a\u0628\u064a"
            }
        ]));
        compare(Logic.parseLrc("[00:01.00]\u0645\u0634\u064a\u062a").lines[0].text, "\u0645\u0634\u064a\u062a");
    }

    function test_sustainedSyllable() {
        const lines = Logic.normalizeLines([{time: 1, end: 3, text: "test", spans: [
            {text: "te", time: 1, end: 1.2},
            {text: "st", time: 1.4, end: 3}
        ]}], 4);
        const words = lines[0].words;
        compare(words.length, 1);
        compare(words[0].text, "test");
        compare(words[0].parts.length, 2);
        // Half the letters are sung in 200 ms. Hold across the gap, then
        // take 1.6 seconds to finish. Seeking back must be deterministic.
        fuzzyCompare(Logic.syllableTime(words, 1.2), 2, 0.001);
        fuzzyCompare(Logic.syllableTime(words, 1.3), 2, 0.001);
        fuzzyCompare(Logic.syllableTime(words, 2.2), 2.5, 0.001);
        compare(Logic.syllableTime(words, 3.1), 3.1);
        fuzzyCompare(Logic.syllableTime(words, 1.1), 1.5, 0.001);
        const scaled = Logic.scaleLines(lines, 1.25);
        fuzzyCompare(Logic.syllableTime(scaled[0].words, 2.75), 3.125, 0.001);
    }

    function test_oldProportionalTimingCanBeUpgraded() {
        const lines = [0, 2, 4, 6].map(t => ({time: t, text: "a bcd", words: [
            {time: t, end: t + 0.25, text: "a"}, {time: t + 0.25, end: t + 1, text: "bcd"}
        ]}));
        verify(!Logic.hasRichTiming(lines));
        lines[0].words[1].end += 0.5;
        verify(Logic.hasRichTiming(lines));
    }

    function test_gradualHeldWordAccent() {
        function strength(duration) {
            return Logic.wordLook({ time: 0, end: duration }, 4, 0, 4, duration / 2).hold;
        }
        compare(strength(0.35), 0);
        verify(strength(0.9) > 0);
        verify(strength(1.448) > strength(0.9));
        fuzzyCompare(strength(1.49), strength(1.51), 0.02);
        compare(Logic.wordLook({ time: 0, end: 2 }, 4, 0, 4, 2.1).hold, 0);
    }

    function test_ttmlKeepsRealTimingsOnly() {
        const lines = Logic.parseTtml('<p begin="1s" end="3s">two words</p>'
            + '<p begin="4s" end="7s"><span begin="4s" end="4.2s">te</span><span begin="4.2s" end="7s">st</span></p>');
        compare(lines[0].text, "two words");
        verify(!lines[0].words);
        compare(lines[1].words[0].parts[1].time, 4.2);
    }

    function test_scaleLines() {
        const scaled = Logic.scaleLines([
            { text: "a", time: 10 },
            { text: "b", time: 20 }
        ], 1.25);
        compare(scaled[0].time, 12.5);
        compare(scaled[1].time, 25);
        compare(scaled[1].text, "b");
        compare(Logic.scaleLines(scaled, 0)[0].time, 12.5);
    }
}
