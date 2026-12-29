pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Caelestia.Services
import "../utils/scripts/lyrics.js" as Logic

// One lyrics source for the desktop overlay and the dashboard media tab, so both show the same
// lines at the same moment.
//
// It keeps BetterLyrics (Better Lyrics TTML/QQ, then LRCLIB with an optional AI metadata hint)
// and the shell's C++
// Lyrics service in step with the active player, then picks one provider:
//   1. BetterLyrics when it has timed lyrics for this recording;
//   2. otherwise the C++ Lyrics service's timed lyrics (its own backends and the candidate picker
//      in the media tab), as soon as they are ready for this track;
//   3. otherwise plain lyrics (shown unsynced), an instrumental track, or nothing.
//
// The timing offset is the C++ service's per-track offset (Lyrics.offset, saved per
// "artist - title" in its lyrics map), so an adjustment made for one recording is kept for it and
// applies to whichever provider is showing. A positive offset delays the lyrics.
Singleton {
    id: root

    readonly property MprisPlayer player: Players.active
    readonly property bool isAeri: !!player && (player.desktopEntry === "ytm-rs"
        || player.identity === "Aeri" || player.dbusName === "org.mpris.MediaPlayer2.ytm_rs")

    // "playing" | "paused" | "stopped". A player with no track counts as stopped.
    readonly property string playback: {
        const p = root.player;
        if (!p || (p.trackTitle ?? "").length === 0)
            return "stopped";
        if (p.playbackState === MprisPlaybackState.Playing || p.isPlaying)
            return "playing";
        if (p.playbackState === MprisPlaybackState.Paused)
            return "paused";
        return "stopped";
    }

    readonly property bool betterDone: BetterLyrics.status !== "loading" && BetterLyrics.status !== "idle"
    readonly property bool betterMatchesTrack: root.player
        && BetterLyrics.trackKey === BetterLyrics.makeKey(
            String(root.player.trackArtist ?? ""), String(root.player.trackTitle ?? ""),
            String(root.player.trackAlbum ?? ""), Number(root.player.length ?? 0))
    readonly property bool shellMatchesTrack: root.player
        && Lyrics.trackArtist === String(root.player.trackArtist ?? "")
        && Lyrics.trackTitle === String(root.player.trackTitle ?? "")
    readonly property string provider: {
        if (root.betterMatchesTrack && BetterLyrics.hasLyrics)
            return "better";
        if (root.shellMatchesTrack && Lyrics.hasLyrics)
            return "shell";
        return "";
    }

    // "idle" | "loading" | "synced" | "plain" | "instrumental" | "none"
    readonly property string status: {
        if (!root.player || (root.player.trackTitle ?? "").length === 0)
            return "idle";
        if (root.provider.length > 0)
            return "synced";
        if (!root.betterMatchesTrack || !root.betterDone || Lyrics.loading)
            return "loading";
        if (BetterLyrics.status === "plain")
            return "plain";
        if (BetterLyrics.status === "instrumental")
            return "instrumental";
        return "none";
    }

    // [{ time, text }] for the chosen provider; "" text marks an instrumental gap.
    readonly property var originalLines: {
        if (root.provider === "better")
            return BetterLyrics.timingScale === 1 ? BetterLyrics.lines
                : Logic.scaleLines(BetterLyrics.lines, BetterLyrics.timingScale);
        if (root.provider === "shell") {
            const texts = Lyrics.lyrics;
            const out = [];
            for (let i = 0; i < texts.length; i++) {
                const text = Logic.isInstrumentalMarker(texts[i]) ? "" : String(texts[i]).replace(/\u00A0/g, " ").trim();
                out.push({
                    "time": Lyrics.rawTimeForIndex(i),
                    "text": text
                });
            }
            return BetterLyrics.timingScale === 1 ? out : Logic.scaleLines(out, BetterLyrics.timingScale);
        }
        return [];
    }
    readonly property string originalPlainText: root.status === "plain" ? BetterLyrics.plainText : ""

    // --- AI translation (Arabic only) ---
    property bool showTranslation: false
    property bool translating: false
    property string translationError: ""
    property int _translateSerial: 0
    property string _translateTrackKey: ""
    property var _translatePayload: ({})
    readonly property var translations: BetterLyrics.translations || ({})
    readonly property string translationLanguage: "ar"
    readonly property var currentTranslation: {
        const list = root.translations[root.translationLanguage];
        return Array.isArray(list) ? list : null;
    }
    readonly property bool hasTranslation: {
        const list = root.currentTranslation;
        if (!list || list.length === 0)
            return false;
        if (root.status === "synced")
            return list.length === root.originalLines.length;
        if (root.status === "plain")
            return list.length === root.originalPlainText.split(/\r?\n/).length;
        return false;
    }
    readonly property bool translationActive: root.showTranslation && root.hasTranslation
    readonly property var lines: root.originalLines
    readonly property var texts: root.lines.map(l => l.text)
    readonly property string plainText: root.originalPlainText

    function translationForIndex(index: int): string {
        if (!root.translationActive || root.status !== "synced" || index < 0)
            return "";
        const list = root.currentTranslation;
        if (!list || index >= list.length)
            return "";
        const value = list[index];
        return typeof value === "string" ? value : "";
    }
    readonly property bool approximate: root.provider === "better" && BetterLyrics.approximate
    readonly property var matchInfo: root.provider === "better" ? BetterLyrics.matchInfo : null
    readonly property string unisonCredit: {
        const credit = root.matchInfo?.credit;
        if (!credit?.video)
            return "";
        const url = "https://unison.betterlyrics.org/";
        let text = '<a href="' + url + 'song/' + encodeURIComponent(credit.video) + '">Lyrics from Unison</a>';
        if (credit.name && credit.key) {
            const name = String(credit.name).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
            text += ' · <a href="' + url + 'curator/' + encodeURIComponent(credit.key) + '">' + name + '</a>';
        }
        return text;
    }
    readonly property string sourceLabel: root.provider === "better" ? BetterLyrics.source : (root.provider === "shell" ? "Shell lyrics" : (root.status === "plain" ? BetterLyrics.source : ""))
    readonly property bool arabic: Logic.isMostlyArabic(root.lines.length > 0 ? root.lines : root.plainText.split("\n"))

    // Seconds; positive delays the lyrics. Saved per track by the C++ service.
    readonly property real offset: Lyrics.offset
    readonly property real offsetStep: 0.05
    readonly property real timingScale: BetterLyrics.timingScale
    readonly property real timingScaleStep: 0.01

    function indexForTime(position: real): int {
        return Logic.indexForTime(root.lines, position, root.offset);
    }

    function currentIndex(): int {
        return root.player ? root.indexForTime(root.player.position) : -1;
    }

    function timeForIndex(index: int): real {
        return Logic.timeForIndex(root.lines, index, root.offset);
    }

    function msUntilNextLine(position: real): real {
        return Logic.msUntilNextLine(root.lines, position, root.offset, root.player ? (root.player.rate || 1) : 1);
    }

    function rowsForIndex(index: int): var {
        return Logic.rowsForIndex(root.lines, index);
    }

    // Word timing for a line, or [] when the source is line-synced only.
    function wordsForIndex(index: int): var {
        const line = root.lines[index];
        return line && line.words && line.words.length > 0 ? line.words : [];
    }

    function lineStartForIndex(index: int): real {
        const line = root.lines[index];
        return line ? Number(line.time) : NaN;
    }

    // Time the line stops being sung: the next line's start, else its last word end.
    function lineEndForIndex(index: int): real {
        const line = root.lines[index];
        if (!line)
            return NaN;
        const next = root.lines[index + 1];
        if (next && Number(next.time) > Number(line.time))
            return Number(next.time);
        if (line.words && line.words.length > 0) {
            const last = line.words[line.words.length - 1];
            if (isFinite(last.end))
                return Number(last.end);
        }
        return NaN;
    }

    function overlayState(state: var): var {
        return Logic.overlayState(state);
    }

    function isInstrumentalMarker(text: string): bool {
        return Logic.isInstrumentalMarker(text);
    }

    function seekToLine(index: int): void {
        const p = root.player;
        const t = root.timeForIndex(index);
        if (p && p.canSeek && t >= 0)
            p.position = t;
    }

    function nudgeOffset(delta: real): void {
        Lyrics.offset = Math.round((Lyrics.offset + delta) * 1000) / 1000;
    }

    function resetOffset(): void {
        Lyrics.offset = 0;
    }

    function nudgeTimingScale(delta: real): void {
        BetterLyrics.timingScale = Math.round(Math.max(0.65, Math.min(1.5,
            BetterLyrics.timingScale + delta)) * 1000) / 1000;
        BetterLyrics.persistTimingScale();
    }

    function resetTimingScale(): void {
        BetterLyrics.timingScale = 1.0;
        BetterLyrics.persistTimingScale();
    }

    function toggleTranslation(): void {
        if (root.translating)
            return;
        if (root.hasTranslation) {
            root.showTranslation = !root.showTranslation;
            return;
        }
        root.requestTranslation();
    }

    function _cancelTranslation(): void {
        if (!root.translating && !translateProc.running)
            return;
        root._translateSerial += 1;
        root.translating = false;
        if (translateProc.running)
            translateProc.running = false;
    }

    function requestTranslation(): void {
        if (root.translating)
            return;
        if (root.status !== "synced" && root.status !== "plain")
            return;
        const sourceLines = root.status === "synced"
            ? root.originalLines.map(line => String(line.text || ""))
            : root.originalPlainText.split(/\r?\n/);
        if (!sourceLines.some(line => line.trim().length > 0)) {
            root.translationError = qsTr("No lyrics text to translate.");
            return;
        }
        root._translateSerial += 1;
        root._translateTrackKey = BetterLyrics.trackKey + "\u0001" + BetterLyrics.aeriKey;
        root.showTranslation = false;
        root.translating = true;
        root.translationError = "";
        root._translatePayload = {
            artist: BetterLyrics.trackArtist,
            title: BetterLyrics.trackTitle,
            album: BetterLyrics.trackAlbum,
            language: "ar",
            language_label: "Arabic",
            lines: sourceLines
        };
        translateProc.serial = root._translateSerial;
        translateProc.raw = "";
        translateProc.command = ["python3", Quickshell.shellPath("scripts/lyrics_translate.py"), "translate"];
        translateProc.stdinEnabled = true;
        translateProc.running = true;
    }

    function _onTranslationFinished(code: int, text: string, serial: int): void {
        if (serial !== root._translateSerial)
            return;
        root.translating = false;
        let result = null;
        try {
            result = JSON.parse(String(text || "").trim());
        } catch (e) {}
        if (code !== 0 || !result || result.status !== "ok" || !Array.isArray(result.lines)) {
            root.showTranslation = false;
            root.translationError = (result && (result.message || result.error)) || qsTr("Lyrics translation failed.");
            return;
        }
        if (BetterLyrics.trackKey + "\u0001" + BetterLyrics.aeriKey !== root._translateTrackKey)
            return;
        const current = root.status === "synced" ? root.texts : root.originalPlainText.split(/\r?\n/);
        if (current.length !== root._translatePayload.lines.length
            || current.some((text, i) => text !== root._translatePayload.lines[i]))
            return;
        const expected = root._translatePayload.lines ? root._translatePayload.lines.length : 0;
        if (result.lines.length !== expected) {
            root.showTranslation = false;
            root.translationError = qsTr("The AI returned an incomplete translation.");
            return;
        }
        if (!BetterLyrics.saveTranslation("ar", result.lines)) {
            root.showTranslation = false;
            root.translationError = qsTr("Could not save the translation.");
            return;
        }
        root.translationError = "";
        root.showTranslation = true;
    }

    // --- Track sync: the only place that tells the providers what is playing. ---

    property string syncedKey: ""

    function syncTrack(): void {
        const p = root.player;
        const title = p ? String(p.trackTitle ?? "") : "";
        if (!p || title.length === 0) {
            if (root.syncedKey !== "") {
                fallbackDelay.stop();
                root._cancelTranslation();
                root.translationError = "";
                root.syncedKey = "";
                BetterLyrics.clearTrack();
                Lyrics.clearTrack();
            }
            return;
        }
        const artist = String(p.trackArtist ?? "");
        const album = String(p.trackAlbum ?? "");
        const duration = Number(p.length ?? 0);
        BetterLyrics.aeriArtwork = root.isAeri ? String(p.trackArtUrl ?? "") : null;
        const key = BetterLyrics.makeKey(artist, title, album, duration);
        if (key === root.syncedKey)
            return;
        root._cancelTranslation();
        root.translationError = "";
        root.syncedKey = key;
        fallbackDelay.stop();
        // The C++ service debounces loading; clear its old lines now so a new track cannot
        // briefly display the previous song while its metadata already says the new title.
        Lyrics.clearTrack();
        if (typeof Lyrics.setFallbackNeeded === "function")
            Lyrics.setFallbackNeeded(false);
        Lyrics.setTrack(artist, title, album, duration);
        BetterLyrics.setTrack(artist, title, album, duration);
        root.updateFallback();
    }

    // Older plugins keep their original lookup behavior.
    function updateFallback(): void {
        if (!root.syncedKey || typeof Lyrics.setFallbackNeeded !== "function")
            return;
        if (BetterLyrics.loading) {
            fallbackDelay.restart();
            return;
        }
        fallbackDelay.stop();
        Lyrics.setFallbackNeeded(!BetterLyrics.hasLyrics && BetterLyrics.status !== "instrumental");
    }

    Timer {
        id: fallbackDelay
        interval: 1500
        onTriggered: Lyrics.setFallbackNeeded(true)
    }

    Connections {
        target: BetterLyrics
        function onStatusChanged() { root.updateFallback(); }
    }

    // Metadata often arrives field by field (title, then artist, then length); wait a moment so
    // one track change makes one request instead of three.
    Timer {
        id: syncDebounce

        interval: 150
        onTriggered: root.syncTrack()
    }

    onPlayerChanged: syncDebounce.restart()
    Component.onCompleted: root.syncTrack()

    // Lets us see later whether the C++ fallback provider is still needed.
    onProviderChanged: {
        if (root.provider === "shell")
            console.info("Lyrics: using C++ shell provider for", root.player ? root.player.trackArtist : "", "-", root.player ? root.player.trackTitle : "");
    }

    Process {
        id: translateProc
        property int serial: -1
        property string raw: ""
        stdinEnabled: true
        onStarted: {
            write(JSON.stringify(root._translatePayload) + "\n");
            stdinEnabled = false;
        }
        stdout: SplitParser {
            onRead: data => translateProc.raw += data
        }
        onExited: exitCode => {
            const out = translateProc.raw;
            translateProc.raw = "";
            root._onTranslationFinished(exitCode, out, translateProc.serial);
        }
    }

    Connections {
        target: root.player
        ignoreUnknownSignals: true

        function onTrackTitleChanged() {
            syncDebounce.restart();
        }
        function onTrackArtistChanged() {
            syncDebounce.restart();
        }
        function onTrackAlbumChanged() {
            syncDebounce.restart();
        }
        function onTrackArtUrlChanged() {
            if (root.isAeri)
                syncDebounce.restart();
        }
        function onLengthChanged() {
            syncDebounce.restart();
        }
    }
}
