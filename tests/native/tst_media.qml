import QtQuick
import QtTest
import Caelestia.Components
import "../../utils/scripts/lyrics.js" as Logic

TestCase {
    name: "NativeMedia"

    LyricsClock { id: clock }
    VisualiserBars { id: bars; compression: 0.45 }
    LyricsRenderer {
        id: lyrics
        width: 400
        words: [{time: 0, end: 1.5, text: "test"}]
        playhead: 0.5
    }

    function test_lyricsPaletteChange() {
        tryCompare(lyrics, "ready", true);
        const height = lyrics.implicitHeight;
        lyrics.accentColor = "#a6d4ba";
        lyrics.baseColor = "#c3cace";
        compare(lyrics.accentColor, Qt.rgba(166 / 255, 212 / 255, 186 / 255, 1));
        compare(lyrics.baseColor, Qt.rgba(195 / 255, 202 / 255, 206 / 255, 1));
        compare(lyrics.playhead, 0.5);
        compare(lyrics.implicitHeight, height);
        verify(lyrics.ready);
    }

    function test_timelineMatchesFallback() {
        const times = [0.6, 3, 3.2, 3.4, 8];
        const lines = times.map(time => ({time: time}));
        clock.reset(times, 0, 0.15);
        for (const shift of [0.15, -0.2]) {
            for (let ms = 0; ms <= 9000; ms += 17) {
                const t = ms / 1000;
                clock.seek(t, shift);
                const index = Logic.indexAtTime(lines, t + shift);
                compare(clock.lineIndex, index);
                fuzzyCompare(clock.cursor, Logic.scrollPhase(lines, index, t + shift), 0.000001);
            }
        }
        let expected = clock.position;
        for (const sample of [9, 9.03, 9.01, 45, 2, 2.2]) {
            expected = Logic.advanceClock(expected, sample, 0.016, 1.5);
            clock.advance(sample, 0.016, 1.5);
            fuzzyCompare(clock.position, expected, 0.000001);
        }
        clock.reset([], 0, 0);
        compare(clock.lineIndex, -1);
        compare(clock.cursor, -1);
    }

    function test_visualiserGoesIdle() {
        bars.values = [0.25, 1.8, 0.6];
        verify(!bars.settled);
        for (let i = 0; i < 120 && !bars.settled; ++i)
            bars.advance(1 / 60);
        verify(bars.settled);
        bars.values = [0.25, 1.8, 0.6];
        verify(bars.settled);
        bars.values = [0.7];
        verify(!bars.settled);
        bars.values = [];
        verify(bars.settled);
    }
}
