pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../utils/scripts/lyrics.js" as Logic

// Real-lyrics provider for the desktop overlay and the dashboard media tab (through LyricsSource).
//
// Order: Better Lyrics TTML, Better Lyrics QQ (QRC), then LRCLIB through scripts/lrclib_lyrics.py.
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
    property bool betterLyricsAuthDenied: false

    readonly property bool loading: status === "loading"
    readonly property bool hasLyrics: status === "synced" && lines.length > 0
    readonly property string effectiveApiKey: apiKey.length > 0 ? apiKey : (Quickshell.env("BETTER_LYRICS_API_KEY") || "")
    onEffectiveApiKeyChanged: betterLyricsAuthDenied = false

    // Results are kept for the session so skipping back to a track does not refetch it. Only real
    // answers are cached; misses and network errors are retried on the next play.
    property var cache: ({})
    property var _pendingCacheRead: null
    property var _pendingCacheWrite: null

    function cacheMetadata(): var {
        return { artist: root.trackArtist, title: root.trackTitle, album: root.trackAlbum };
    }

    function startPersistentCacheRead(serial: int): void {
        const request = { serial: serial, metadata: root.cacheMetadata() };
        if (persistentCacheRead.running) {
            root._pendingCacheRead = request;
            persistentCacheRead.running = false;
            return;
        }
        root.launchPersistentCacheRead(request);
    }

    function launchPersistentCacheRead(request: var): void {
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
        root.cache[root.trackKey] = cached;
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
        if (root.betterLyricsAuthDenied)
            root.startLrclib(serial);
        else
            root.fetchTtml(serial, root.trackArtist, root.trackTitle, root.trackAlbum, root.trackDuration);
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
                const cached = root.cache;
                cached[root.trackKey] = state;
                root.cache = cached;
                root.applyState(state);
                root.error = "";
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
        return artist + "\u0001" + title + "\u0001" + album + "\u0001" + Math.round(duration);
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
        root.cancelRequests();
        root.requestSerial += 1;

        root.trackArtist = a;
        root.trackTitle = t;
        root.trackAlbum = al;
        root.trackDuration = d;
        root.trackKey = key;
        root.error = "";
        root.translations = ({});

        const cached = root.cache[key];
        if (cached) {
            root.timingScale = Number(cached.timingScale) > 0 ? Number(cached.timingScale) : 1.0;
            root.timingScaleLocked = cached.timingScaleLocked === true;
            root.translations = root.unpackTranslations(cached.translations || {});
            root.applyState(cached);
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
            root.startPersistentCacheRead(root.requestSerial);
        }
    }

    function clearTrack(): void {
        root.cancelRequests();
        root.requestSerial += 1;
        root.trackKey = "";
        root.trackArtist = "";
        root.trackTitle = "";
        root.trackAlbum = "";
        root.trackDuration = 0;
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
            if (serial !== root.requestSerial) {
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
        root.getJson(url, serial, function (err, text) {
            if (serial !== root.requestSerial)
                return;
            if (err === "HTTP 401" || err === "HTTP 403") {
                root.betterLyricsAuthDenied = true;
                root.startLrclib(serial);
                return;
            }
            if (!err) {
                try {
                    const obj = JSON.parse(text);
                    const ttml = obj && obj.ttml ? String(obj.ttml) : "";
                    if (ttml.length > 0 && root.applyTimed(serial, root.parseTtml(ttml), "Better Lyrics (TTML)"))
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
        root.getJson(url, serial, function (err, text) {
            if (serial !== root.requestSerial)
                return;
            if (err === "HTTP 401" || err === "HTTP 403")
                root.betterLyricsAuthDenied = true;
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
            root.startLrclib(serial);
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
        if (serial !== root.requestSerial)
            return;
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
            const cached = root.cache;
            cached[root.trackKey] = savedState;
            root.cache = cached;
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
        if (serial !== root.requestSerial)
            return;
        if (root.trackTitle.length === 0) {
            root.finish(serial, {
                "status": "none",
                "reason": "No track title"
            });
            return;
        }
        lrclibProc.raw = "";
        lrclibProc.serial = serial;
        lrclibProc.command = ["python3", Quickshell.shellPath("scripts/lrclib_lyrics.py"), "--artist", root.trackArtist, "--title", root.trackTitle, "--album", root.trackAlbum, "--duration", String(root.trackDuration)];
        if (lrclibProc.running) {
            // An older run is still exiting; start this one when it has.
            lrclibProc.pendingSerial = serial;
            lrclibProc.running = false;
            return;
        }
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
                if (next === root.requestSerial) {
                    lrclibProc.serial = next;
                    Qt.callLater(() => {
                        if (lrclibProc.serial === root.requestSerial && !lrclibProc.running)
                            lrclibProc.running = true;
                    });
                }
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

    // QRC files start with title/credit rows before the actual lyrics.
    function cleanQrc(parsed, title, artist) {
        const out = [];
        for (let i = 0; i < parsed.length; i++) {
            const item = parsed[i];
            const text = item.text;
            if (/^(lyrics|composed|written|produced|arranged)\s+by\s*[:：]/i.test(text))
                continue;
            if (/^(作词|作曲|编曲|制作人|监制)\s*[:：]/.test(text))
                continue;
            if (title && artist && text === title + " - " + artist)
                continue;
            if (title && text === title && item.time < 5)
                continue;
            out.push(item);
        }
        return out;
    }

    function fromCodePoint(cp) {
        if (String.fromCodePoint)
            return String.fromCodePoint(cp);
        if (cp <= 0xFFFF)
            return String.fromCharCode(cp);
        cp -= 0x10000;
        return String.fromCharCode(0xD800 + (cp >> 10), 0xDC00 + (cp & 0x3FF));
    }

    function decodeEntities(s) {
        if (s === undefined || s === null)
            return "";
        return String(s).replace(/&#x([0-9a-fA-F]+);/g, function (_, h) {
            return root.fromCodePoint(parseInt(h, 16));
        }).replace(/&#([0-9]+);/g, function (_, d) {
            return root.fromCodePoint(parseInt(d, 10));
        }).replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&");
    }

    // Text of one <p> block. Background-vocal spans (ttm:role="x-bg") are skipped, matching the
    // midnight-shell parser; everything else contributes its text.
    function paragraphText(body) {
        const tokenRe = /<[^>]*>|[^<]+/g;
        const stack = [];
        let out = "";
        let m;
        while ((m = tokenRe.exec(body)) !== null) {
            const tok = m[0];
            if (tok.charAt(0) === "<") {
                const isClose = /^<\s*\//.test(tok);
                const selfClosing = /\/\s*>$/.test(tok);
                const nameMatch = /^<\s*\/?\s*([A-Za-z0-9:_-]+)/.exec(tok);
                const name = nameMatch ? nameMatch[1].toLowerCase() : "";
                if (name === "br") {
                    if (stack.indexOf(true) === -1)
                        out += " ";
                    continue;
                }
                if (name !== "span")
                    continue;
                if (isClose) {
                    if (stack.length > 0)
                        stack.pop();
                } else if (!selfClosing) {
                    stack.push(/(?:ttm:)?role\s*=\s*["']x-bg["']/i.test(tok));
                }
            } else if (stack.indexOf(true) === -1) {
                out += tok;
            }
        }
        return root.decodeEntities(out).replace(/\u00A0/g, " ").replace(/\s+/g, " ").trim();
    }

    // Word timing of one <p> block: timed <span begin/end> pieces keep their times, other text
    // uses the line time. Background-vocal spans (ttm:role="x-bg") are skipped. Untimed text
    // tokens between spans stay word separators.
    function paragraphWords(body, lineStart, lineEnd) {
        const tokenRe = /<[^>]*>|[^<]+/g;
        const stack = [];
        const spans = [];
        let m;
        function attrTime(tok, name) {
            const re = new RegExp("\\b" + name + "\\s*=\\s*[\"']([^\"']*)[\"']", "i");
            const hit = re.exec(tok);
            return hit ? root.parseTime(hit[1]) : NaN;
        }
        function add(text) {
            let time = NaN;
            let end = NaN;
            for (let i = stack.length - 1; i >= 0; i--) {
                if (isFinite(stack[i].time)) {
                    time = stack[i].time;
                    end = stack[i].end;
                    break;
                }
            }
            if (!isFinite(time)) {
                time = lineStart;
                end = lineEnd;
            }
            spans.push({ text: text, time: time, end: end });
        }
        while ((m = tokenRe.exec(body)) !== null) {
            const tok = m[0];
            if (tok.charAt(0) === "<") {
                const isClose = /^<\s*\//.test(tok);
                const selfClosing = /\/\s*>$/.test(tok);
                const nameMatch = /^<\s*\/?\s*([A-Za-z0-9:_-]+)/.exec(tok);
                const name = nameMatch ? nameMatch[1].toLowerCase() : "";
                if (name === "br") {
                    if (!stack.some(e => e.skip))
                        add(" ");
                    continue;
                }
                if (name !== "span")
                    continue;
                if (isClose) {
                    if (stack.length > 0)
                        stack.pop();
                } else if (!selfClosing) {
                    const skip = /(?:ttm:)?role\s*=\s*["']x-bg["']/i.test(tok) || stack.some(e => e.skip);
                    const time = attrTime(tok, "begin");
                    let end = attrTime(tok, "end");
                    if (!isFinite(end)) {
                        const dur = attrTime(tok, "dur");
                        if (isFinite(dur) && isFinite(time))
                            end = time + dur;
                    }
                    stack.push({ skip: skip, time: time, end: end });
                }
            } else if (!stack.some(e => e.skip)) {
                add(root.decodeEntities(tok).replace(/\u00A0/g, " "));
            }
        }
        return Logic.wordsFromSpans(spans, lineStart, lineEnd);
    }

    function parseTime(value) {
        return Logic.parseTime(value);
    }

    function parseTtml(ttml) {
        const out = [];
        if (!ttml)
            return out;
        const pRe = /<p\b([^>]*)>([\s\S]*?)<\/p>/g;
        let m;
        while ((m = pRe.exec(ttml)) !== null) {
            const attrs = m[1] || "";
            const body = m[2] || "";
            const beginMatch = /\bbegin\s*=\s*["']([^"']*)["']/i.exec(attrs);
            const time = beginMatch ? root.parseTime(beginMatch[1]) : NaN;
            if (!isFinite(time))
                continue;
            const endMatch = /\bend\s*=\s*["']([^"']*)["']/i.exec(attrs);
            const durMatch = /\bdur\s*=\s*["']([^"']*)["']/i.exec(attrs);
            let end = endMatch ? root.parseTime(endMatch[1]) : NaN;
            if (!isFinite(end) && durMatch)
                end = time + root.parseTime(durMatch[1]);
            const words = root.paragraphWords(body, time, end);
            const joined = words.map(w => w.text).join(" ");
            const text = words.length > 0 ? joined : root.paragraphText(body);
            if (text.length === 0)
                continue;
            const item = {
                "time": time,
                "end": end,
                "text": text
            };
            if (words.length > 0)
                item.words = words;
            out.push(item);
        }
        return out;
    }

    // Word timing of one QRC row. Standard rows write "word(startMs,durMs)"; the older form
    // writes "<startMs,durMs>word". Any other text becomes one untimed span.
    function parseQrcWords(content, lineStart, lineEnd) {
        const spans = [];
        const roundRe = /([^()]*?)\((\d+),(\d+)\)/g;
        let m;
        while ((m = roundRe.exec(content)) !== null) {
            const text = root.decodeEntities(m[1]).replace(/\u00A0/g, " ");
            const start = parseInt(m[2], 10) / 1000;
            const end = (parseInt(m[2], 10) + parseInt(m[3], 10)) / 1000;
            if (text.length > 0)
                spans.push({ text: text, time: start, end: end });
        }
        if (spans.length === 0) {
            const angleRe = /<(\d+),(\d+)>/g;
            let lastStart = NaN;
            let lastEnd = NaN;
            let lastIndex = 0;
            while ((m = angleRe.exec(content)) !== null) {
                const chunk = content.slice(lastIndex, m.index);
                if (chunk.length > 0 && isFinite(lastStart))
                    spans.push({ text: root.decodeEntities(chunk).replace(/\u00A0/g, " "), time: lastStart, end: lastEnd });
                lastStart = parseInt(m[1], 10) / 1000;
                lastEnd = (parseInt(m[1], 10) + parseInt(m[2], 10)) / 1000;
                lastIndex = angleRe.lastIndex;
            }
            const tail = content.slice(lastIndex);
            if (tail.length > 0 && isFinite(lastStart))
                spans.push({ text: root.decodeEntities(tail).replace(/\u00A0/g, " "), time: lastStart, end: lastEnd });
        }
        return Logic.wordsFromSpans(spans, lineStart, lineEnd);
    }

    // QRC payload from /qq/getLyrics: either the QrcInfos XML wrapper or bare QRC content.
    // Line entries look like "[startMs,durationMs]text(wordStart,wordDur) ...". LRC rows are
    // accepted too, with the same rules as LRCLIB (several timestamps per row, [offset:]).
    function parseQrc(payload) {
        const out = [];
        if (!payload)
            return out;
        let content = String(payload);

        // QRC attributes are not XML-escaped, so a lyric that contains a quote would cut a
        // non-greedy match short. The value is the last quoted part of the tag, so match
        // greedily up to the tag close instead.
        const attr = /LyricContent\s*=\s*"([\s\S]*)"\s*\/>/.exec(content);
        if (attr) {
            content = attr[1];
        } else {
            const attr2 = /LyricContent\s*=\s*"([\s\S]*)"\s*>/.exec(content);
            if (attr2)
                content = attr2[1];
        }

        content = root.decodeEntities(content);
        const rows = content.split(/\r?\n/);
        const lrcRows = [];
        for (let i = 0; i < rows.length; i++) {
            const raw = rows[i];
            const qrc = /^\s*\[(\d+),(\d+)\]\s*(.*)$/.exec(raw);
            if (qrc) {
                const time = parseInt(qrc[1], 10) / 1000;
                const dur = parseInt(qrc[2], 10) / 1000;
                const lineEnd = dur > 0 ? time + dur : NaN;
                const words = root.parseQrcWords(qrc[3], time, lineEnd);
                let text;
                if (words.length > 0) {
                    text = words.map(w => w.text).join(" ");
                } else {
                    text = qrc[3].replace(/\(\d+,\d+\)/g, "").replace(/<\d+,\d+>/g, "");
                    text = root.decodeEntities(text).replace(/\s+/g, " ").trim();
                }
                if (text.length > 0) {
                    const item = {
                        "time": time,
                        "end": lineEnd,
                        "text": text
                    };
                    if (words.length > 0)
                        item.words = words;
                    out.push(item);
                }
                continue;
            }
            if (/^\s*\[(\d+:\d+|offset:)/i.test(raw))
                lrcRows.push(raw);
        }

        // Plain LRC lines are also accepted as a last resort.
        if (lrcRows.length > 0) {
            const lrc = Logic.parseLrc(lrcRows.join("\n")).lines;
            for (let j = 0; j < lrc.length; j++)
                out.push(lrc[j]);
        }
        return out;
    }
}
