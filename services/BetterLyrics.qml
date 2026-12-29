pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../utils/scripts/lyrics.js" as Logic

// Real-lyrics provider for the desktop overlay and the dashboard media tab (through LyricsSource).
//
// Local timings take priority. Unison and NetEase run alongside the existing
// TTML, QQ and LRCLIB chain until a word-timed result is available.
// An AI metadata helper may suggest an artist/title when catalog searches miss; it never supplies
// lyrics or timing. When only plain lyrics exist they are exposed as
// plain text (status "plain") and never given invented timestamps; when nothing matches, status is
// "none".
//
// Every request carries the serial of the track it was made for. A result that arrives after the
// track changed is dropped before it can be shown or cached, so an old song's lyrics never appear
// on, or get saved under, the next song.
//
// API: https://api.betterlyrics.org/getLyrics (TTML) and /qq/getLyrics (QRC fallback). Both are
// keyless for cache hits; BETTER_LYRICS_API_KEY unlocks uncached queries.
Singleton {
    id: root

    property bool enabled: true
    property string apiKey: ""

    property string trackKey: ""
    property string trackArtist: ""
    property string trackTitle: ""
    property string trackAlbum: ""
    property real trackDuration: 0
    property var aeriArtwork: null
    property string aeriKey: ""

    // "idle" | "loading" | "synced" | "plain" | "instrumental" | "none"
    property string status: "idle"

    // [{ time: <seconds>, text: <line> }, ...] sorted by time. Text "" marks an instrumental gap.
    property var lines: []
    property var texts: []
    // Plain (unsynced) lyrics when no timed lyrics matched this recording.
    property string plainText: ""
    // True when the match is the same song and version but its length differs by more than 2 s
    // (for example a music video with a longer intro). The per-recording offset can correct it.
    property bool approximate: false
    property real timingScale: 1.0
    property bool timingScaleLocked: false
    property var matchInfo: null
    property string error: ""
    property string source: ""
    // Saved line-aligned translations keyed by language code, e.g. { ar: ["...", ...] }.
    property var translations: ({})

    property int requestSerial: 0
    property var activeXhr: null
    // Request seams; tests replace them to avoid the network and the LRCLIB process.
    property var fetchJson: function (url, serial, done) {
        root.getJson(url, serial, done);
    }
    property var fallbackToLrclib: function (serial) {
        if (serial !== root.requestSerial || root.hasLyrics)
            return;
        if (richDelay.running)
            root.startRichLookup(serial);
        if (richProc.running)
            lrclibDelay.restart();
        else
            root.startLrclib(serial);
    }

    readonly property bool loading: status === "loading"
    readonly property bool hasLyrics: status === "synced" && lines.length > 0
    readonly property bool richTiming: hasLyrics && Logic.hasRichTiming(lines)
    readonly property string effectiveApiKey: apiKey.length > 0 ? apiKey : (Quickshell.env("BETTER_LYRICS_API_KEY") || "")

    // Only successful results go into the in-memory LRU. Disk entries stay intact.
    readonly property int cacheLimit: 15
    property var cache: ({})
    property var _recentKeys: []

    function remember(state: var): void {
        if (!root.trackKey)
            return;
        const keys = root._recentKeys;
        const index = keys.indexOf(root.trackKey);
        if (index >= 0)
            keys.splice(index, 1);
        keys.push(root.trackKey);
        root.cache[root.trackKey] = state;
        if (keys.length > root.cacheLimit)
            delete root.cache[keys.shift()];
    }
    property var _pendingCacheRead: null
    property var _pendingCacheWrite: null

    function cacheMetadata(): var {
        const metadata = { artist: root.trackArtist, title: root.trackTitle, album: root.trackAlbum, duration: root.trackDuration };
        if (root.aeriKey)
            metadata.aeri_key = root.aeriKey;
        return metadata;
    }

    function startPersistentCacheRead(serial: int, retry: bool): void {
        const request = { serial: serial, metadata: root.cacheMetadata() };
        if (root.aeriArtwork !== null) {
            request.metadata.aeri_art = root.aeriArtwork;
            request.metadata.retry = retry;
        }
        if (persistentCacheRead.running) {
            root._pendingCacheRead = request;
            persistentCacheRead.running = false;
            return;
        }
        root.launchPersistentCacheRead(request);
    }

    function launchPersistentCacheRead(request: var): void {
        if (request.serial !== root.requestSerial)
            return;
        persistentCacheRead.serial = request.serial;
        persistentCacheRead.raw = "";
        persistentCacheRead.payload = request.metadata;
        persistentCacheRead.command = ["python3", Quickshell.shellPath("scripts/lyrics_cache.py"), "get"];
        persistentCacheRead.stdinEnabled = true;
        persistentCacheRead.running = true;
    }

    function persistTimingScale(): void {
        if (root.trackTitle.length === 0) return;
        root.timingScaleLocked = true;
        const state = root.cache[root.trackKey];
        if (state) {
            state.timingScale = root.timingScale;
            state.timingScaleLocked = true;
        }
        const payload = Object.assign(root.cacheMetadata(), {
            timing_scale: root.timingScale,
            scale_locked: true
        });
        root.queuePersistentCacheWrite("scale", payload);
    }

    function unpackTranslations(value): var {
        const out = ({});
        if (!value || typeof value !== "object")
            return out;
        for (const language in value) {
            const entry = value[language];
            const lines = entry && Array.isArray(entry.lines) ? entry.lines : (Array.isArray(entry) ? entry : null);
            if (!lines || lines.length === 0)
                continue;
            out[language] = lines.map(line => String(line === undefined || line === null ? "" : line));
        }
        return out;
    }

    function saveTranslation(language: string, lines: var): bool {
        const lang = String(language || "").trim().toLowerCase();
        if (!lang || root.trackTitle.length === 0 || !Array.isArray(lines) || lines.length === 0)
            return false;
        const cleaned = lines.map(line => String(line === undefined || line === null ? "" : line));
        const updated = Object.assign({}, root.translations);
        updated[lang] = cleaned;
        root.translations = updated;
        const cached = Object.assign({}, root.cache[root.trackKey] || {}, { translations: updated });
        root.remember(cached);
        root.queuePersistentCacheWrite("put-translation", Object.assign(root.cacheMetadata(), {
            language: lang,
            lines: cleaned
        }));
        return true;
    }

    function queuePersistentCacheWrite(action: string, payload: var): void {
        if (persistentCacheWrite.running) {
            root._pendingCacheWrite = { action: action, payload: payload };
            return;
        }
        root.launchPersistentCacheWrite(action, payload);
    }

    function launchPersistentCacheWrite(action: string, payload: var): void {
        persistentCacheWrite.action = action;
        persistentCacheWrite.payload = payload;
        persistentCacheWrite.command = ["python3", Quickshell.shellPath("scripts/lyrics_cache.py"), action];
        persistentCacheWrite.stdinEnabled = true;
        persistentCacheWrite.running = true;
    }

    function startProviderLookup(serial: int): void {
        if (serial !== root.requestSerial) return;
        // Fast TTML hits and quick skips should not start a Python worker.
        richDelay.restart();
        root.fetchTtml(serial, root.trackArtist, root.trackTitle, root.trackAlbum, root.trackDuration);
    }

    Timer {
        id: richDelay
        interval: 350
        onTriggered: root.startRichLookup(root.requestSerial)
    }

    Timer {
        id: lrclibDelay
        interval: 900
        onTriggered: root.startLrclib(root.requestSerial)
    }

    function startRichLookup(serial: int): void {
        if (root.aeriKey || root.richTiming || serial !== root.requestSerial)
            return;
        richDelay.stop();
        if (richProc.running) {
            if (richProc.serial === serial)
                return;
            richProc.pendingSerial = serial;
            richProc.running = false;
            return;
        }
        richProc.serial = serial;
        richProc.raw = "";
        richProc.stdinEnabled = true;
        richProc.running = true;
    }

    function acceptRich(serial: int, result: var): void {
        if (serial !== root.requestSerial || root.aeriKey || root.richTiming || !result?.text)
            return;
        let parsed;
        if (result.format === "ttml")
            parsed = Logic.parseTtml(result.text);
        else if (result.format === "lrc")
            parsed = Logic.parseLrc(result.text).lines;
        else if (result.format === "yrc")
            parsed = Logic.cleanQrc(Logic.parseYrc(result.text), root.trackTitle, root.trackArtist);
        else
            return;
        const lines = Logic.normalizeLines(parsed, root.trackDuration);
        if (!Logic.hasRichTiming(lines))
            return;
        root.finish(serial, {
            status: "synced", lines: lines, timingScale: 1,
            source: result.format === "yrc" ? "NetEase (YRC)" : "Unison",
            match: { duration: root.trackDuration, credit: result.credit || null }
        });
    }

    Process {
        id: richProc
        property int serial: -1
        property int pendingSerial: -1
        property string raw: ""
        command: ["python3", Quickshell.shellPath("scripts/rich_lyrics.py")]
        onStarted: {
            if (serial === root.requestSerial)
                write(JSON.stringify(root.cacheMetadata()) + "\n");
            stdinEnabled = false;
        }
        stdout: SplitParser { onRead: data => richProc.raw += data }
        onExited: exitCode => {
            const serial = richProc.serial;
            const next = richProc.pendingSerial;
            richProc.pendingSerial = -1;
            if (next >= 0) {
                Qt.callLater(() => root.startRichLookup(next));
                return;
            }
            if (serial !== root.requestSerial)
                return;
            if (exitCode === 0) {
                let result;
                try { result = JSON.parse(richProc.raw); } catch (e) { }
                root.acceptRich(serial, result);
            }
            richProc.raw = "";
            if (lrclibDelay.running) {
                lrclibDelay.stop();
                root.startLrclib(serial);
            }
        }
    }

    // Aeri writes its file asynchronously after changing tracks. Keep the
    // regular lyrics visible during a single late check for word timings.
    Timer {
        id: aeriRetry
        interval: 5000
        onTriggered: root.startPersistentCacheRead(root.requestSerial, true)
    }

    Process {
        id: persistentCacheRead
        property string raw: ""
        property int serial: -1
        property var payload: ({})
        property var pending: null
        stdinEnabled: true
        onStarted: {
            write(JSON.stringify(payload) + "\n");
            stdinEnabled = false;
        }
        stdout: SplitParser { onRead: data => persistentCacheRead.raw += data }
        onExited: {
            const serial = persistentCacheRead.serial;
            const output = persistentCacheRead.raw.trim();
            persistentCacheRead.raw = "";
            if (root._pendingCacheRead) {
                const next = root._pendingCacheRead;
                root._pendingCacheRead = null;
                Qt.callLater(() => root.launchPersistentCacheRead(next));
                return;
            }
            if (serial !== root.requestSerial) return;
            let result = null;
            try { result = output ? JSON.parse(output) : null; } catch (e) { }
            if (result?.state?.aeri_key) {
                const lines = Logic.normalizeLines(result.state.lines, root.trackDuration);
                if (!Logic.hasVocalLines(lines)) {
                    result = null;
                } else {
                    result.state.lines = lines;
                    root.aeriKey = result.state.aeri_key;
                }
            }
            if (persistentCacheRead.payload.retry) {
                if (!root.aeriKey) return;
                root.requestSerial += 1;
                root.cancelRequests();
            } else if (root.aeriArtwork !== null && !root.aeriKey) {
                aeriRetry.restart();
            }
            if (result) {
                const scale = Number(result.timing_scale);
                root.timingScale = isFinite(scale) && scale > 0 ? Math.min(1.5, Math.max(0.65, scale)) : 1.0;
                root.timingScaleLocked = result.scale_locked === true;
                root.translations = root.unpackTranslations(result.translations);
            }
            if (result && result.status === "hit" && result.state) {
                const state = Object.assign({}, result.state, {
                    timingScale: root.timingScale,
                    timingScaleLocked: root.timingScaleLocked,
                    translations: root.translations
                });
                root.remember(state);
                root.applyState(state);
                root.error = "";
                root.startRichLookup(serial);
                if (state.source === "Better Lyrics (TTML)" && !root.richTiming)
                    root.fetchQq(serial, root.trackArtist, root.trackTitle, root.trackAlbum, root.trackDuration);
                return;
            }
            root.startProviderLookup(serial);
        }
    }

    Process {
        id: persistentCacheWrite
        property string action: "put"
        property var payload: ({})
        property var pending: null
        stdinEnabled: true
        onStarted: {
            write(JSON.stringify(payload) + "\n");
            stdinEnabled = false;
        }
        onExited: {
            if (!root._pendingCacheWrite) return;
            const next = root._pendingCacheWrite;
            root._pendingCacheWrite = null;
            Qt.callLater(() => root.launchPersistentCacheWrite(next.action, next.payload));
        }
    }

    // XMLHttpRequest.timeout covers Qt builds that honour it; this is the backstop for the ones
    // that do not.
    Timer {
        id: requestTimeout

        interval: 25000
        repeat: false

        onTriggered: {
            if (root.activeXhr)
                root.activeXhr.abort();
        }
    }

    function makeKey(artist: string, title: string, album: string, duration: real): string {
        return artist + "\u0001" + title + "\u0001" + album + "\u0001" + Math.round(duration)
            + (root.aeriArtwork === null ? "" : "\u0001aeri:" + root.aeriArtwork);
    }

    function setTrack(artist: string, title: string, album: string, duration: real): void {
        if (!root.enabled) {
            root.clearTrack();
            return;
        }

        const a = String(artist ?? "");
        const t = String(title ?? "");
        const al = String(album ?? "");
        const d = Number(duration ?? 0);
        const key = root.makeKey(a, t, al, d);

        if (key === root.trackKey && root.status !== "idle")
            return;

        // Anything still running belongs to the previous track.
        root.requestSerial += 1;
        root.cancelRequests();

        root.trackArtist = a;
        root.trackTitle = t;
        root.trackAlbum = al;
        root.trackDuration = d;
        root.aeriKey = "";
        root.trackKey = key;
        root.error = "";
        root.translations = ({});

        const cached = root.cache[key];
        if (cached) {
            root.remember(cached);
            root.aeriKey = cached.aeri_key || "";
            root.timingScale = Number(cached.timingScale) > 0 ? Number(cached.timingScale) : 1.0;
            root.timingScaleLocked = cached.timingScaleLocked === true;
            root.translations = root.unpackTranslations(cached.translations || {});
            root.applyState(cached);
            if (root.aeriArtwork !== null && !root.aeriKey)
                aeriRetry.restart();
            return;
        }
        root.timingScale = 1.0;
        root.timingScaleLocked = false;

        root.applyState({
            "status": t.length > 0 ? "loading" : "none",
            "lines": [],
            "plain": "",
            "source": "",
            "approximate": false,
            "match": null
        });
        if (t.length > 0) {
            root.startPersistentCacheRead(root.requestSerial, false);
        }
    }

    function clearTrack(): void {
        root.requestSerial += 1;
        root.cancelRequests();
        root.trackKey = "";
        root.trackArtist = "";
        root.trackTitle = "";
        root.trackAlbum = "";
        root.trackDuration = 0;
        root.aeriKey = "";
        root.timingScale = 1.0;
        root.timingScaleLocked = false;
        root.error = "";
        root.translations = ({});
        root.applyState({
            "status": "idle",
            "lines": [],
            "plain": "",
            "source": "",
            "approximate": false,
            "match": null
        });
    }

    function cancelRequests(): void {
        aeriRetry.stop();
        root.cancelProviders();
    }

    function cancelProviders(): void {
        richDelay.stop();
        lrclibDelay.stop();
        richProc.pendingSerial = -1;
        if (richProc.running)
            richProc.running = false;
        requestTimeout.stop();
        if (root.activeXhr) {
            const xhr = root.activeXhr;
            root.activeXhr = null;
            try {
                xhr.abort();
            } catch (e) {}
        }
        lrclibProc.pendingSerial = -1;
        if (lrclibProc.running)
            lrclibProc.running = false;
    }

    function applyState(state: var): void {
        const lines = state.lines || [];
        const texts = [];
        for (let i = 0; i < lines.length; i++)
            texts.push(lines[i].text);
        root.lines = lines;
        root.texts = texts;
        root.plainText = state.plain || "";
        root.source = state.source || "";
        root.approximate = !!state.approximate;
        root.matchInfo = state.match || null;
        root.status = state.status || "idle";
    }

    // Index of the current line at player position `time`, with `offset` seconds (positive delays
    // the lyrics). Same 100 ms lead as the C++ Lyrics service.
    function indexForTime(time: real, offset: real): int {
        return Logic.indexForTime(root.lines, time, offset || 0);
    }

    function buildUrl(endpoint: string, artist: string, title: string, album: string, duration: real): string {
        let url = endpoint + "?s=" + encodeURIComponent(title) + "&a=" + encodeURIComponent(artist) + "&al=" + encodeURIComponent(album);
        if (isFinite(duration) && duration > 0)
            url += "&d=" + Math.round(duration);
        return url;
    }

    function getJson(url: string, serial: int, done: var): void {
        const xhr = new XMLHttpRequest();
        let finished = false;

        function finish(err, text) {
            if (finished)
                return;
            finished = true;
            if (root.activeXhr === xhr) {
                requestTimeout.stop();
                root.activeXhr = null;
            }
            done(err, text);
        }

        xhr.open("GET", url);
        if (root.effectiveApiKey.length > 0)
            xhr.setRequestHeader("X-API-Key", root.effectiveApiKey);
        xhr.timeout = 20000;
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            if (serial !== root.requestSerial || root.richTiming) {
                finish("stale", null);
                return;
            }
            if (xhr.status >= 200 && xhr.status < 300)
                finish(null, xhr.responseText);
            else
                finish("HTTP " + xhr.status, null);
        };
        xhr.ontimeout = function () {
            finish("timeout", null);
        };
        xhr.onerror = function () {
            finish("network error", null);
        };
        root.activeXhr = xhr;
        requestTimeout.restart();
        try {
            xhr.send();
        } catch (e) {
            finish("send failed", null);
        }
    }

    function fetchTtml(serial: int, artist: string, title: string, album: string, duration: real): void {
        const url = root.buildUrl("https://api.betterlyrics.org/getLyrics", artist, title, album, duration);
        root.fetchJson(url, serial, function (err, text) {
            if (serial !== root.requestSerial || root.richTiming)
                return;
            if (err === "HTTP 401" || err === "HTTP 403") {
                root.fallbackToLrclib(serial);
                return;
            }
            if (!err) {
                try {
                    const obj = JSON.parse(text);
                    const ttml = obj && obj.ttml ? String(obj.ttml) : "";
                    if (ttml.length > 0 && root.applyTimed(serial, root.parseTtml(ttml), "Better Lyrics (TTML)") && root.richTiming)
                        return;
                } catch (e) {
                    // Fall through to the QRC endpoint.
                }
            }
            root.fetchQq(serial, artist, title, album, duration);
        });
    }

    function fetchQq(serial: int, artist: string, title: string, album: string, duration: real): void {
        const url = root.buildUrl("https://api.betterlyrics.org/qq/getLyrics", artist, title, album, duration);
        root.fetchJson(url, serial, function (err, text) {
            if (serial !== root.requestSerial || root.richTiming)
                return;
            if (!err) {
                try {
                    const obj = JSON.parse(text);
                    const qrc = obj && obj.lyrics ? String(obj.lyrics) : "";
                    if (root.applyTimed(serial, root.cleanQrc(root.parseQrc(qrc), title, artist), "Better Lyrics (QQ)"))
                        return;
                } catch (e) {
                    // Fall through to LRCLIB.
                }
            }
            if (!root.hasLyrics)
                root.fallbackToLrclib(serial);
        });
    }

    // Normalises timed lines (markers become gaps, long silences become gaps) and applies them.
    // Returns false when nothing sung is left, so the caller can try the next source.
    function applyTimed(serial: int, parsed: var, src: string): bool {
        if (serial !== root.requestSerial)
            return true; // stale: stop the chain without touching the current track
        const lines = Logic.normalizeLines(parsed, root.trackDuration);
        if (!Logic.hasVocalLines(lines))
            return false;
        root.finish(serial, {
            "status": "synced",
            "lines": lines,
            "plain": "",
            "source": src,
            "approximate": false,
            "match": null
        });
        return true;
    }

    function finish(serial: int, state: var): void {
        if (serial !== root.requestSerial || root.richTiming)
            return;
        if (root.hasLyrics || root.status === "plain") {
            if (!Logic.hasRichTiming(state.lines || []))
                return;
            if (root.plainText || root.texts.length !== state.lines.length
                || state.lines.some((line, i) => line.text !== root.texts[i]))
                root.translations = ({});
        }
        const scale = Number(state.timingScale);
        if (!root.timingScaleLocked && isFinite(scale) && scale > 0)
            root.timingScale = Math.min(1.5, Math.max(0.65, scale));
        const savedState = Object.assign({}, state, {
            timingScale: root.timingScale,
            timingScaleLocked: root.timingScaleLocked,
            translations: root.translations
        });
        root.applyState(savedState);
        root.error = state.status === "none" ? (state.reason || "No lyrics found") : "";
        if (state.status === "synced" || state.status === "plain" || state.status === "instrumental") {
            root.remember(savedState);
            if (root.richTiming)
                root.cancelProviders();
            const payload = Object.assign(root.cacheMetadata(), {
                state: savedState,
                timing_scale: root.timingScale,
                scale_locked: root.timingScaleLocked
            });
            root.queuePersistentCacheWrite("put", payload);
        }
        console.info("Lyrics:", state.status, state.source || "", (state.lines || []).length, "lines for", root.trackArtist, "-", root.trackTitle);
    }

    function startLrclib(serial: int): void {
        if (serial !== root.requestSerial || root.hasLyrics)
            return;
        if (root.trackTitle.length === 0) {
            root.finish(serial, {
                "status": "none",
                "reason": "No track title"
            });
            return;
        }
        if (lrclibProc.running) {
            if (lrclibProc.serial === serial)
                return;
            // An older run is still exiting; start this one when it has.
            lrclibProc.pendingSerial = serial;
            lrclibProc.running = false;
            return;
        }
        lrclibProc.raw = "";
        lrclibProc.serial = serial;
        lrclibProc.command = ["python3", Quickshell.shellPath("scripts/lrclib_lyrics.py"), "--artist", root.trackArtist, "--title", root.trackTitle, "--album", root.trackAlbum, "--duration", String(root.trackDuration)];
        lrclibProc.running = true;
    }

    Process {
        id: lrclibProc

        property string raw: ""
        property int serial: -1
        property int pendingSerial: -1

        stdout: SplitParser {
            onRead: data => lrclibProc.raw += data
        }

        onExited: exitCode => {
            const out = lrclibProc.raw.trim();
            const serial = lrclibProc.serial;
            lrclibProc.raw = "";

            if (lrclibProc.pendingSerial >= 0) {
                const next = lrclibProc.pendingSerial;
                lrclibProc.pendingSerial = -1;
                Qt.callLater(() => root.startLrclib(next));
                return;
            }

            // Result for a track that is no longer playing: never shown, never cached.
            if (serial !== root.requestSerial)
                return;

            let result = null;
            if (exitCode === 0 && out.length > 0) {
                try {
                    result = JSON.parse(out);
                } catch (e) {
                    console.warn("Lyrics: LRCLIB output parse error", e);
                }
            }
            if (!result || typeof result !== "object") {
                root.finish(serial, {
                    "status": "none",
                    "reason": "LRCLIB lookup failed"
                });
                return;
            }

            if (result.status === "synced") {
                const lines = Logic.normalizeLines(result.lines || [], root.trackDuration);
                if (Logic.hasVocalLines(lines)) {
                    root.finish(serial, {
                        "status": "synced",
                        "lines": lines,
                        "plain": "",
                        "source": result.approximate ? "LRCLIB (approximate match)" : "LRCLIB",
                        "approximate": !!result.approximate,
                        "timingScale": Number(result.timingScale) || 1.0,
                        "match": result.match || null
                    });
                    return;
                }
            }
            if (result.status === "plain" && result.plain) {
                root.finish(serial, {
                    "status": "plain",
                    "lines": [],
                    "plain": String(result.plain),
                    "source": "LRCLIB (not synced)",
                    "approximate": !!result.approximate,
                    "match": result.match || null
                });
                return;
            }
            if (result.status === "instrumental") {
                root.finish(serial, {
                    "status": "instrumental",
                    "lines": [],
                    "plain": "",
                    "source": "LRCLIB",
                    "approximate": false,
                    "match": result.match || null
                });
                return;
            }
            root.finish(serial, {
                "status": "none",
                "reason": result.reason || "No lyrics found"
            });
        }
    }

    // Parsing lives in utils/scripts/lyrics.js so node tests can cover it.
    function parseTime(value) {
        return Logic.parseTime(value);
    }

    function parseTtml(ttml) {
        return Logic.parseTtml(ttml);
    }

    function parseQrcWords(content, lineStart, lineEnd) {
        return Logic.parseQrcWords(content, lineStart, lineEnd);
    }

    function parseQrc(payload) {
        return Logic.parseQrc(payload);
    }

    function cleanQrc(parsed, title, artist) {
        return Logic.cleanQrc(parsed, title, artist);
    }
}
