import QtQuick
import QtTest

// Exercises services/BetterLyrics.qml with stub Quickshell modules (tests/qml/stubs).
// run_qml_tests.sh copies the service without its "pragma Singleton" line so it can be created
// here. The checks are synchronous, so no network reply can arrive while they run.
TestCase {
    id: tc

    name: "BetterLyrics"

    property var svc: null

    function init() {
        const c = Qt.createComponent(Qt.resolvedUrl("../generated/services/BetterLyricsUnderTest.qml"));
        verify(c.status === Component.Ready, c.errorString());
        svc = c.createObject(tc);
        verify(svc !== null);
    }

    function cleanup() {
        if (svc) {
            svc.clearTrack();
            svc.destroy();
        }
        svc = null;
    }

    function syncedState(text) {
        return {
            status: "synced",
            lines: [
                {
                    time: 1,
                    text: text
                }
            ],
            plain: "",
            source: "test",
            approximate: false,
            match: null
        };
    }

    function test_staleResultIsDroppedAndNotCached() {
        svc.setTrack("Artist A", "Song A", "", 200);
        compare(svc.status, "loading");
        const serialA = svc.requestSerial;
        const keyA = svc.trackKey;

        svc.setTrack("Artist B", "Song B", "", 180);
        verify(svc.requestSerial !== serialA);

        // A's answer arrives late.
        svc.finish(serialA, syncedState("A's line"));
        verify(svc.applyTimed(serialA, [
            {
                time: 2,
                text: "A's other line"
            }
        ], "test"));
        compare(svc.status, "loading");
        compare(svc.lines.length, 0);
        verify(svc.cache[keyA] === undefined, "stale result must not be cached under A");
        verify(svc.cache[svc.trackKey] === undefined, "stale result must not be cached under B");

        // B's own answer is applied and cached under B.
        svc.finish(svc.requestSerial, syncedState("B's line"));
        compare(svc.status, "synced");
        compare(svc.lines[0].text, "B's line");
        verify(svc.cache[svc.trackKey] !== undefined);
    }

    function test_clearTrackInvalidatesPending() {
        svc.setTrack("Artist", "Song", "", 200);
        const serial = svc.requestSerial;
        svc.clearTrack();
        svc.finish(serial, syncedState("late"));
        compare(svc.status, "idle");
        compare(svc.lines.length, 0);
    }

    function test_plainResultHasNoTiming() {
        svc.setTrack("Artist", "Song", "", 200);
        svc.finish(svc.requestSerial, {
            status: "plain",
            lines: [],
            plain: "one\ntwo",
            source: "LRCLIB (not synced)"
        });
        compare(svc.status, "plain");
        compare(svc.lines.length, 0);
        verify(!svc.hasLyrics);
        compare(svc.plainText, "one\ntwo");
    }

    function test_missIsNotCached() {
        svc.setTrack("Artist", "Song", "", 200);
        svc.finish(svc.requestSerial, {
            status: "none",
            reason: "no matching recording"
        });
        compare(svc.status, "none");
        verify(svc.cache[svc.trackKey] === undefined);
    }

    function test_aeriLateTimingOverridesOnlyCurrentTrack() {
        svc.aeriArtwork = "art";
        svc.setTrack("Artist", "Song", "", 200);
        const read = svc.data.find(child => child.command?.[2] === "get");
        verify(!!read);
        compare(read.payload.aeri_art, "art");
        const serial = svc.requestSerial;
        read.running = false;
        read.raw = JSON.stringify({ status: "hit", state: syncedState("fallback") });
        read.exited(0);
        compare(svc.lines[0].text, "fallback");
        svc.startPersistentCacheRead(serial, true);
        read.running = false;
        read.raw = JSON.stringify({status: "hit", state: {
            status: "synced", aeri_key: "id/provider", source: "Aeri", lines: [
                {time: 1, end: 4, text: "test", spans: [
                    {time: 1, end: 1.2, text: "te"}, {time: 1.2, end: 4, text: "st"}]}
            ]
        }});
        read.exited(0);
        svc.finish(serial, syncedState("late"));
        compare(svc.lines[0].words[0].parts[1].end, 4);
        compare(svc.cacheMetadata().aeri_key, "id/provider");
        svc.aeriArtwork = null;
        svc.setTrack("Artist", "Song", "", 200);
        compare(svc.status, "loading");
        verify(!svc.cacheMetadata().aeri_key);
    }

    function test_independentUpgradeAndStaleResults() {
        svc.setTrack("Artist", "Song", "", 120);
        const serial = svc.requestSerial;
        const yrc = {format: "yrc", text: "[1000,3000](1000,200,0)te(1200,2000,0)st (3200,800,0)case"};
        svc.finish(serial, syncedState("old"));
        svc.acceptRich(serial, yrc);
        compare(svc.source, "NetEase (YRC)");
        compare(svc.lines[0].words[0].parts[1].end, 3.2);
        compare(svc.lines[0].words[1].time, 3.2);
        svc.finish(serial, syncedState("late"));
        compare(svc.lines[0].text, "test case");
        svc.setTrack("Other", "Song", "", 120);
        svc.acceptRich(serial, yrc);
        compare(svc.status, "loading");
    }

    function test_cachedLineLyricsGetBackgroundUpgrade() {
        svc.setTrack("Artist", "Song", "", 120);
        const read = svc.data.find(child => child.command?.[2] === "get");
        read.running = false;
        read.raw = JSON.stringify({status: "hit", state: syncedState("fallback")});
        read.exited(0);
        compare(svc.texts[0], "fallback");
        const worker = svc.data.find(child => child.command?.[1]?.endsWith("rich_lyrics.py"));
        verify(worker.running);
        worker.raw = JSON.stringify({format: "lrc", text: "[00:01.00]<00:01.00>test <00:01.20>case<00:02.00>",
            credit: {video:"abcdefghijk", name:"Editor", key:"id"}});
        worker.exited(0);
        compare(svc.source, "Unison");
        compare(svc.matchInfo.credit.name, "Editor");
        compare(svc.lines[0].words[1].end, 2);
        verify(svc.richTiming);
    }

    function test_lineOnlyTtmlDoesNotBlockQq() {
        svc.setTrack("Artist", "Song", "", 120);
        svc.fetchJson = function (url, serial, done) {
            if (url.includes("/qq/"))
                done(null, JSON.stringify({lyrics: "[1000,2000]test (1000,200)case(1200,1800)"}));
            else
                done(null, JSON.stringify({ttml: '<p begin="1s" end="3s">test case</p>'}));
        };
        svc.fetchTtml(svc.requestSerial, "Artist", "Song", "", 120);
        compare(svc.source, "Better Lyrics (QQ)");
        verify(svc.richTiming);
    }

    function test_boundedCacheKeepsRecentlyPlayedTracks() {
        for (let i = 0; i < 15; i++) {
            svc.setTrack("Artist", "Song " + i, "", 120);
            svc.finish(svc.requestSerial, syncedState("test"));
        }
        svc.setTrack("Artist", "Song 0", "", 120);
        const recent = svc.trackKey;
        svc.timingScale = 1.15;
        svc.persistTimingScale();
        svc.setTrack("Artist", "Song 15", "", 120);
        svc.finish(svc.requestSerial, syncedState("test"));
        compare(Object.keys(svc.cache).length, 15);
        verify(svc.cache[recent] !== undefined);
        verify(svc.cache[svc.makeKey("Artist", "Song 1", "", 120)] === undefined);
        svc.setTrack("Artist", "Song 0", "", 120);
        compare(svc.timingScale, 1.15);
        verify(svc.timingScaleLocked);
    }

    function test_fastRichResultSkipsExtraWorkers() {
        svc.fetchJson = function (url, serial, done) {
            done(null, JSON.stringify({ttml: '<p begin="1s" end="3s"><span begin="1s" end="3s">test</span></p>'}));
        };
        svc.setTrack("Artist", "Song", "", 120);
        svc.startProviderLookup(svc.requestSerial);
        verify(svc.richTiming);
        verify(!svc.data.some(child => child.interval === 350 && child.running));
        verify(!svc.data.some(child => child.command?.[1]?.endsWith("rich_lyrics.py") && child.running));
    }

    function test_workerFailureStartsFallbackWithoutWaiting() {
        svc.fetchJson = function (url, serial, done) { done("HTTP 401", null); };
        svc.setTrack("Artist", "Song", "", 120);
        svc.startProviderLookup(svc.requestSerial);
        const worker = svc.data.find(child => child.command?.[1]?.endsWith("rich_lyrics.py"));
        worker.running = false;
        worker.exited(1);
        const fallback = svc.data.find(child => child.command?.[1]?.endsWith("lrclib_lyrics.py"));
        verify(fallback.running);
        verify(!svc.data.some(child => child.interval === 900 && child.running));
        svc.startLrclib(svc.requestSerial);
        compare(fallback.pendingSerial, -1);
    }

    function test_richWorkerCancelsDeferredLrclib() {
        svc.fetchJson = function (url, serial, done) { done("HTTP 401", null); };
        svc.setTrack("Artist", "Song", "", 120);
        svc.startProviderLookup(svc.requestSerial);
        const worker = svc.data.find(child => child.command?.[1]?.endsWith("rich_lyrics.py"));
        const delay = svc.data.find(child => child.interval === 900);
        verify(worker.running && delay.running);
        worker.raw = JSON.stringify({ format: "yrc", text: "[1000,1200](1000,200,0)te(1200,1000,0)st" });
        worker.running = false;
        worker.exited(0);
        verify(svc.richTiming);
        verify(!delay.running);
        verify(!svc.data.some(child => child.command?.[1]?.endsWith("lrclib_lyrics.py") && child.running));
    }

    function test_cachedTrackIsRestored() {
        svc.setTrack("Artist", "Song", "", 200);
        svc.finish(svc.requestSerial, syncedState("hello"));
        svc.setTrack("Other", "Track", "", 100);
        svc.setTrack("Artist", "Song", "", 200);
        compare(svc.status, "synced");
        compare(svc.lines[0].text, "hello");
    }

    function test_markersBecomeGapsAndOnlyMarkersFallThrough() {
        svc.setTrack("Artist", "Song", "", 200);
        // Nothing sung: the chain must go on to the next source.
        verify(!svc.applyTimed(svc.requestSerial, [
            {
                time: 1,
                text: "[Instrumental]"
            },
            {
                time: 5,
                text: "\u266A"
            }
        ], "test"));
        compare(svc.status, "loading");
        verify(svc.applyTimed(svc.requestSerial, [
            {
                time: 1,
                text: "Don't break my heart"
            },
            {
                time: 5,
                text: "[Instrumental]"
            },
            {
                time: 9,
                text: "Let me introduce myself"
            }
        ], "test"));
        compare(svc.texts, ["Don't break my heart", "", "Let me introduce myself"]);
    }

    function test_parseTtml() {
        const ttml = '<tt><body><div>' + '<p begin="00:00:01.000" end="00:00:03.000"><span>Hello</span> <span>there</span></p>' + '<p begin="00:00:10.000" end="00:00:12.000">Again</p>' + '</div></body></tt>';
        const lines = svc.parseTtml(ttml);
        compare(lines.length, 2);
        compare(lines[0].time, 1);
        compare(lines[0].end, 3);
        compare(lines[1].text, "Again");
    }

    function test_parseQrcAndLrcRows() {
        const qrc = '<QrcInfos><LyricInfo><Lyric_1 LyricType="1" LyricContent="[1000,2000]Hel(1000,500)lo(1500,500)\n[5000,1000]World(5000,1000)"/></LyricInfo></QrcInfos>';
        const lines = svc.parseQrc(qrc);
        compare(lines.length, 2);
        compare(lines[0].text, "Hello");
        compare(lines[0].end, 3);
        compare(lines[0].words.length, 1);
        compare(lines[0].words[0].text, "Hello");
        compare(lines[0].words[0].time, 1);
        compare(lines[0].words[0].end, 2);
        const lrc = svc.parseQrc("[00:01.00][00:20.00]Twice");
        compare(lrc.length, 2);
        compare(lrc[1].time, 20);
        compare(lrc[1].text, "Twice");
    }

    function test_authErrorFallsBackToLrclibOnEveryTrack() {
        const calls = [];
        const lrclib = [];
        svc.fetchJson = function (url, serial, done) {
            calls.push(url);
            done("HTTP 401", null);
        };
        svc.fallbackToLrclib = function (serial) {
            lrclib.push(serial);
        };

        svc.setTrack("Artist", "Song A", "", 200);
        const serialA = svc.requestSerial;
        svc.fetchTtml(serialA, "Artist", "Song A", "", 200);
        compare(calls.length, 1);
        compare(lrclib.length, 1);
        compare(lrclib[0], serialA);

        // A 401 on one track must not disable Better Lyrics for later tracks.
        svc.setTrack("Artist", "Song B", "", 200);
        const serialB = svc.requestSerial;
        svc.fetchTtml(serialB, "Artist", "Song B", "", 200);
        compare(calls.length, 2);
        compare(lrclib.length, 2);
        compare(lrclib[1], serialB);
    }

    function test_ttmlWordSpans() {
        const ttml = '<tt><body><div>' + '<p begin="00:00:01.000" end="00:00:03.000"><span begin="00:00:01.000" end="00:00:01.500">Hello</span> <span begin="00:00:01.500" end="00:00:03.000">world</span></p>' + '</div></body></tt>';
        const lines = svc.parseTtml(ttml);
        compare(lines.length, 1);
        compare(lines[0].text, "Hello world");
        compare(lines[0].words.length, 2);
        compare(lines[0].words[0].time, 1);
        compare(lines[0].words[0].end, 1.5);
        compare(lines[0].words[1].text, "world");
        compare(lines[0].words[1].time, 1.5);
    }
}
