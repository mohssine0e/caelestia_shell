.pragma library

// Pure lyrics helpers shared by BetterLyrics, LyricsSource and the desktop overlay.
// No QML types are used here, so tests/lyrics_logic.test.js can run this file under node.

// Same lead the C++ Lyrics service uses (k_indexFudge): a line becomes current 100 ms
// before its timestamp, so both lyric sources switch lines at the same moment.
var LEAD_SECONDS = 0.1;

// A silence of at least this long between two timed lines becomes an instrumental gap.
var GAP_MIN_SECONDS = 4.0;

// Before the first line, the overlay shows notes only for an intro of at least this long.
var INTRO_NOTES_MIN_SECONDS = 3.0;

// Whole-line markers that mean "no vocals here". Matched against the entire line only, so
// "Don't break my heart" or "Let me introduce myself" stay lyrics.
var MARKER_WORDS = [
    "instrumental", "instrumental break", "intro", "outro", "interlude", "solo",
    "guitar solo", "piano solo", "bridge instrumental", "break", "music", "musical break"
];

function cleanText(text) {
    return String(text === undefined || text === null ? "" : text).replace(/\u00A0/g, " ").replace(/\s+/g, " ").trim();
}

function isInstrumentalMarker(text) {
    var s = cleanText(text);
    if (s.length === 0)
        return true;
    // Only music symbols, dots, ellipses and spaces.
    if (/^[\s\u266A-\u266F\u2669.\u2026\-_*~]+$/.test(s))
        return true;
    // The whole line is one bracketed or bare marker word, e.g. "[Instrumental]", "(Guitar Solo)".
    var inner = s.toLowerCase().replace(/^[\[(\{<\s*]+/, "").replace(/[\])\}>\s*.:]+$/, "").trim();
    inner = inner.replace(/^[\u266A-\u266F\u2669\s]+|[\u266A-\u266F\u2669\s]+$/g, "");
    return MARKER_WORDS.indexOf(inner) !== -1;
}

function isArabic(text) {
    return /[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]/.test(text || "");
}

// True when at least 40% of the non-empty lines contain Arabic script. Decided once per track
// so font size and row height do not change from line to line.
function isMostlyArabic(lines) {
    var total = 0;
    var arabic = 0;
    for (var i = 0; i < (lines ? lines.length : 0); i++) {
        var t = typeof lines[i] === "string" ? lines[i] : (lines[i] ? lines[i].text : "");
        if (!t)
            continue;
        total++;
        if (isArabic(t))
            arabic++;
    }
    return total > 0 && arabic / total >= 0.4;
}

// TTML time expressions: "27.395", "00:00:27.395", "1:02.5", "1250ms", "12s".
function parseTime(value) {
    if (value === undefined || value === null)
        return NaN;
    var s = String(value).trim();
    if (s === "")
        return NaN;
    if (/ms$/i.test(s))
        return parseFloat(s) / 1000;
    if (/s$/i.test(s))
        return parseFloat(s);
    var parts = s.split(":");
    var sec = NaN;
    if (parts.length === 3)
        sec = parseInt(parts[0], 10) * 3600 + parseInt(parts[1], 10) * 60 + parseFloat(parts[2].replace(",", "."));
    else if (parts.length === 2)
        sec = parseInt(parts[0], 10) * 60 + parseFloat(parts[1].replace(",", "."));
    else
        sec = parseFloat(s.replace(",", "."));
    return isFinite(sec) ? sec : NaN;
}

// Builds word entries from timed spans that follow the line's reading order.
// Each span is { text, time, end? }. Text is split on whitespace; characters of one span share
// its duration in proportion to how many non-space characters they are, so a span that holds
// several words still gives every word its own time. Joining word texts with a space gives
// the line text.
function wordsFromSpans(spans, lineStart, lineEnd) {
    var list = [];
    for (var i = 0; i < (spans ? spans.length : 0); i++) {
        var sp = spans[i];
        if (!sp || sp.text === undefined || sp.text === null)
            continue;
        var text = String(sp.text);
        if (text.length === 0)
            continue;
        var start = Number(sp.time);
        if (!isFinite(start))
            start = Number(lineStart);
        if (!isFinite(start))
            start = 0;
        var end = Number(sp.end);
        if (!isFinite(end) || end <= start)
            end = NaN;
        list.push({ text: text, time: start, end: end });
    }
    for (var k = 0; k < list.length; k++) {
        if (!isFinite(list[k].end)) {
            var nextStart = k + 1 < list.length ? list[k + 1].time : NaN;
            if (isFinite(nextStart) && nextStart > list[k].time)
                list[k].end = nextStart;
            else if (isFinite(lineEnd) && lineEnd > list[k].time)
                list[k].end = lineEnd;
        }
    }

    var full = "";
    var cStart = [];
    var cEnd = [];
    for (var s = 0; s < list.length; s++) {
        var seg = list[s];
        var len = seg.text.length;
        var chars = 0;
        for (var n = 0; n < len; n++) {
            if (!/\s/.test(seg.text.charAt(n)))
                chars++;
        }
        var dur = isFinite(seg.end) ? seg.end - seg.time : NaN;
        var seen = 0;
        for (var c = 0; c < len; c++) {
            var ch = seg.text.charAt(c);
            full += ch;
            if (/\s/.test(ch) || chars === 0 || !isFinite(dur)) {
                cStart.push(seg.time);
                cEnd.push(seg.time);
            } else {
                cStart.push(seg.time + dur * (seen / chars));
                cEnd.push(seg.time + dur * ((seen + 1) / chars));
                seen++;
            }
        }
    }

    var words = [];
    var p = 0;
    while (p < full.length) {
        while (p < full.length && /\s/.test(full.charAt(p)))
            p++;
        var a = p;
        while (p < full.length && !/\s/.test(full.charAt(p)))
            p++;
        if (p > a) {
            var wt = full.slice(a, p);
            var ws = cStart[a];
            var we = cEnd[p - 1];
            if (!isFinite(we) || we <= ws)
                we = NaN;
            words.push({ time: ws, end: we, text: wt });
        }
    }
    return words;
}

// Enhanced-LRC word spans: "<00:12.00>Hello <00:12.50>world".
function parseWordTagSpans(rest) {
    var tagRe = /<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>/g;
    var spans = [];
    var lastTime = NaN;
    var lastIndex = 0;
    var m;
    while ((m = tagRe.exec(rest)) !== null) {
        var chunk = rest.slice(lastIndex, m.index);
        if (chunk.length > 0 && isFinite(lastTime))
            spans.push({ text: chunk, time: lastTime, end: NaN });
        var frac = m[3] ? parseFloat("0." + m[3]) : 0;
        lastTime = parseInt(m[1], 10) * 60 + parseInt(m[2], 10) + frac;
        lastIndex = tagRe.lastIndex;
    }
    var tail = rest.slice(lastIndex);
    if (tail.length > 0 && isFinite(lastTime))
        spans.push({ text: tail, time: lastTime, end: NaN });
    for (var i = 0; i < spans.length; i++) {
        if (i + 1 < spans.length)
            spans[i].end = spans[i + 1].time;
    }
    return spans;
}

function shiftSpans(spans, shift) {
    var out = [];
    for (var i = 0; i < spans.length; i++) {
        var s = spans[i];
        out.push({
            text: s.text,
            time: Math.max(0, Math.round((s.time - shift) * 1000) / 1000),
            end: NaN
        });
    }
    for (var j = 0; j + 1 < out.length; j++)
        out[j].end = out[j + 1].time;
    return out;
}

// LRC parser. Handles several timestamps on one line ([00:12.00][01:30.50]Chorus), [mm:ss],
// [mm:ss.x], [mm:ss.xxx] and [mm:ss:xx], ignores metadata tags, and applies the [offset:] tag.
// LRC offset is in milliseconds and a positive value shows lyrics earlier, so it is subtracted.
// Word-level tags (<mm:ss.xx>) are kept as word timing on the line (words array).
// Empty timed lines are kept as "" (instrumental gaps).
// Returns { lines: [{ time, text, words? }], offsetMs }.
function parseLrc(text) {
    var out = [];
    var offsetMs = 0;
    if (!text)
        return { lines: out, offsetMs: 0 };

    var rows = String(text).split(/\r?\n/);
    var stampRe = /\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/g;
    var order = 0;
    for (var o = 0; o < rows.length; o++) {
        var off = /^\s*\[offset:\s*([+-]?\d+(?:\.\d+)?)\s*\]\s*$/i.exec(rows[o]);
        if (off)
            offsetMs = parseFloat(off[1]) || 0;
    }
    var shift = offsetMs / 1000;

    for (var r = 0; r < rows.length; r++) {
        var row = rows[r];
        if (/^\s*\[offset:\s*([+-]?\d+(?:\.\d+)?)\s*\]\s*$/i.test(row))
            continue;

        // Collect the run of timestamps at the start of the row.
        var times = [];
        var rest = row.replace(/^\s+/, "");
        var lead;
        while ((lead = /^\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/.exec(rest)) !== null) {
            var frac = lead[3] ? parseFloat("0." + lead[3]) : 0;
            times.push(parseInt(lead[1], 10) * 60 + parseInt(lead[2], 10) + frac);
            rest = rest.slice(lead[0].length);
        }
        if (times.length === 0)
            continue;

        var spans = parseWordTagSpans(rest);
        for (var i = 0; i < times.length; i++) {
            var t = Math.max(0, Math.round((times[i] - shift) * 1000) / 1000);
            if (spans.length > 0) {
                var words = wordsFromSpans(shiftSpans(spans, shift), t, NaN);
                if (words.length > 0) {
                    var parts = [];
                    for (var w = 0; w < words.length; w++)
                        parts.push(words[w].text);
                    out.push({ time: t, text: cleanText(parts.join(" ")), words: words, order: order++ });
                    continue;
                }
            }
            var lyric = cleanText(rest.replace(/<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>/g, "").replace(stampRe, ""));
            out.push({ time: t, text: lyric, order: order++ });
        }
    }

    out.sort(function (a, b) {
        return a.time - b.time || a.order - b.order;
    });
    var lines = [];
    for (var k = 0; k < out.length; k++) {
        var line = { time: out[k].time, text: out[k].text };
        if (out[k].words && out[k].words.length > 0)
            line.words = out[k].words;
        lines.push(line);
    }
    return { lines: lines, offsetMs: offsetMs };
}

// Cleans word timing for one line and fills missing ends from the next word, the line end,
// the next line or the track duration. Returns null when the line has no word timing.
function normalizeWords(raw, start, end, nextTime, duration) {
    if (!raw || raw.length === 0)
        return null;
    var list = [];
    for (var i = 0; i < raw.length; i++) {
        var w = raw[i];
        if (!w || !isFinite(w.time) || !cleanText(w.text).length)
            continue;
        list.push({
            time: Math.max(0, Number(w.time)),
            end: isFinite(w.end) ? Number(w.end) : NaN,
            text: cleanText(w.text)
        });
    }
    if (list.length === 0)
        return null;
    list.sort(function (a, b) {
        return a.time - b.time;
    });
    for (var j = 0; j < list.length; j++) {
        var cur = list[j];
        var nxt = j + 1 < list.length ? list[j + 1].time : nextTime;
        if (!isFinite(cur.end) || cur.end <= cur.time) {
            if (isFinite(nxt) && nxt > cur.time)
                cur.end = nxt;
            else if (isFinite(end) && end > cur.time)
                cur.end = end;
            else if (isFinite(duration) && duration > cur.time)
                cur.end = duration;
            else
                cur.end = cur.time + 0.35;
        }
        if (isFinite(nxt) && nxt > cur.time && cur.end > nxt)
            cur.end = nxt;
    }
    return list;
}

// Sorts timed lines, turns marker lines into "" gaps, inserts gaps where an end time leaves a
// long silence before the next line (or before the end of the track), and merges repeated gaps.
// Input items: { time, text, end?, words? }. Output items: { time, text, words? }.
function normalizeLines(parsed, duration) {
    var items = [];
    for (var i = 0; i < (parsed ? parsed.length : 0); i++) {
        var it = parsed[i];
        if (!it || !isFinite(it.time))
            continue;
        items.push({
            time: Number(it.time),
            end: isFinite(it.end) ? Number(it.end) : NaN,
            text: cleanText(it.text),
            words: it.words,
            order: i
        });
    }
    items.sort(function (a, b) {
        return a.time - b.time || a.order - b.order;
    });

    var out = [];
    function push(time, text, words) {
        var gap = text.length === 0;
        if (gap && out.length > 0 && out[out.length - 1].text.length === 0)
            return; // already in a gap
        if (gap && out.length === 0)
            return; // the intro before the first line is handled separately
        var line = { time: time, text: text };
        if (!gap && words && words.length > 0)
            line.words = words;
        out.push(line);
    }

    for (var j = 0; j < items.length; j++) {
        var cur = items[j];
        var isMarker = isInstrumentalMarker(cur.text);
        var nextTime = j + 1 < items.length ? items[j + 1].time : (duration > 0 ? duration : NaN);
        var words = isMarker ? null : normalizeWords(cur.words, cur.time, cur.end, nextTime, duration);
        push(cur.time, isMarker ? "" : cur.text, words);
        if (isFinite(cur.end) && cur.end > cur.time) {
            if (isFinite(nextTime) && nextTime - cur.end >= GAP_MIN_SECONDS)
                push(cur.end, "");
        }
    }

    // A trailing gap with nothing after it is kept: it clears the last line during an outro.
    return out;
}

// Scale catalog timestamps to a confirmed speed-altered recording. A value above 1 stretches
// timestamps for slowed audio; below 1 compresses them for faster audio. Word timing is scaled
// with its line.
function scaleLines(lines, factor) {
    var scale = Number(factor);
    if (!isFinite(scale) || scale <= 0)
        scale = 1;
    function sc(v) {
        return Math.max(0, Math.round(Number(v) * scale * 1000) / 1000);
    }
    return (lines || []).map(function (line) {
        var out = {
            time: sc(line.time),
            text: line.text
        };
        if (line.words && line.words.length > 0) {
            out.words = line.words.map(function (w) {
                return {
                    time: sc(w.time),
                    end: isFinite(w.end) ? sc(w.end) : w.end,
                    text: w.text
                };
            });
        }
        return out;
    });
}

function hasVocalLines(lines) {
    for (var i = 0; i < (lines ? lines.length : 0); i++) {
        if (lines[i] && lines[i].text && lines[i].text.length > 0)
            return true;
    }
    return false;
}

// Last line whose start is <= position - offset + lead, or -1 before the first line.
// offset is in seconds; a positive offset delays the lyrics.
function indexForTime(lines, position, offset) {
    if (!lines || lines.length === 0)
        return -1;
    var target = Number(position) - (Number(offset) || 0) + LEAD_SECONDS;
    var lo = 0;
    var hi = lines.length - 1;
    var ans = -1;
    while (lo <= hi) {
        var mid = (lo + hi) >> 1;
        if (lines[mid].time <= target) {
            ans = mid;
            lo = mid + 1;
        } else {
            hi = mid - 1;
        }
    }
    return ans;
}

// Player position at which line `index` starts, including the offset.
function timeForIndex(lines, index, offset) {
    if (!lines || index < 0 || index >= lines.length)
        return -1;
    return Math.max(0, lines[index].time + (Number(offset) || 0));
}

// Milliseconds until the next line becomes current at playback `rate`, or -1 after the last.
function msUntilNextLine(lines, position, offset, rate) {
    var idx = indexForTime(lines, position, offset);
    if (!lines || idx + 1 >= lines.length)
        return -1;
    var r = rate > 0 ? rate : 1;
    var target = Number(position) - (Number(offset) || 0) + LEAD_SECONDS;
    return Math.max(0, (lines[idx + 1].time - target) * 1000 / r);
}

// --- Karaoke timing (ported from Better Lyrics / Aeri) ---------------------------------------
// A word's lit copy sweeps over its dim copy: a linear gradient with a soft edge moves from
// -0.2..-0.1 to 1.4..1.5 across the word over 1.6x its duration, 10% ahead of it. The glow
// starts at 0.8rem and decays to nothing over max(1.2x duration, 1.2 s) with ease. A line
// scales from 0.95 to 1 over 166 ms when it starts.
var KARAOKE = {
    wordOffset: 0.150,
    lineOffset: 0.115,
    swipeLead: 0.1,
    swipeRatio: 1.6,
    startA: -0.2,
    startB: -0.1,
    endA: 1.4,
    endB: 1.5,
    glowRatio: 1.2,
    glowMin: 1.2,
    glowRem: 0.8,
    fadeOut: 0.5,
    lineScaleFrom: 0.95,
    lineScaleSecs: 0.166,
    // Letter wave, group wobble, word bounce and word rise, from Aeri's defaults.
    letters: true,
    waveCrest: 0.05,
    waveSettle: 0.02,
    waveSecs: 0.9,
    waveCrestRatio: 0.4,
    waveEmphasis: 1.11,
    waveLongSecs: 1.5,
    waveRestScale: 1.0,
    wobble: true,
    wobbleSecs: 1.0,
    bounceEnabled: true,
    bounceLift: 0.04,
    bounceScale: 1.04,
    bounceSecs: 0.32,
    bounceSettle: 0,
    bounceSpring: false,
    bounceDurRatio: 0,
    bounceSideEm: 0,
    riseEnabled: true,
    risePx: 3,
    riseSecs: 0.4,
    riseRatio: 0
};

// CSS cubic-bezier timing function (same solver as Aeri). Defaults to ease.
function bezierEase(x, x1, y1, x2, y2) {
    if (x1 === undefined) {
        x1 = 0.25;
        y1 = 0.1;
        x2 = 0.25;
        y2 = 1.0;
    }
    if (x <= 0)
        return 0;
    if (x >= 1)
        return 1;
    function curve(t, a, b) {
        var u = 1 - t;
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t;
    }
    function slope(t, a, b) {
        var u = 1 - t;
        return 3 * u * u * a + 6 * u * t * (b - a) + 3 * t * t * (1 - b);
    }
    var t = x;
    for (var i = 0; i < 8; i++) {
        var e = curve(t, x1, x2) - x;
        if (Math.abs(e) < 1e-6)
            return curve(t, y1, y2);
        var d = slope(t, x1, x2);
        if (Math.abs(d) < 1e-6)
            break;
        t = Math.max(0, Math.min(1, t - e / d));
    }
    var lo = 0;
    var hi = 1;
    t = x;
    for (var j = 0; j < 40; j++) {
        var v = curve(t, x1, x2);
        if (Math.abs(v - x) < 1e-6)
            break;
        if (v < x)
            lo = t;
        else
            hi = t;
        t = (lo + hi) * 0.5;
    }
    return curve(t, y1, y2);
}

// Look of one word at song time `time` (already offset-corrected and led):
// { text, lit (0..1 lit opacity), start, end (gradient edge, in word widths), glow (0..0.8) }.
// `nextTime` is the next word's time and `lineEnd` the time the line stops being sung.
function wordLook(word, nextTime, lineStart, lineEnd, time) {
    var out = { text: word ? word.text : "", lit: 0, start: KARAOKE.startA, end: KARAOKE.startB, glow: 0, e: 0, dur: 0 };
    if (!word)
        return out;
    var dur = word.end - word.time;
    if (!isFinite(dur) || dur <= 0) {
        var fallbackEnd = isFinite(nextTime) ? nextTime : (isFinite(lineEnd) ? lineEnd : word.time + 0.35);
        dur = Math.max(0.08, Math.min(2.5, fallbackEnd - word.time));
    }
    var e = Number(time) - word.time;
    out.e = e;
    out.dur = dur;
    if (!isFinite(e) || e < 0)
        return out;
    var sd = dur * KARAOKE.swipeRatio;
    var p = sd <= 0 ? 1 : Math.max(0, Math.min(1, (e + dur * KARAOKE.swipeLead) / sd));
    out.start = KARAOKE.startA + (KARAOKE.endA - KARAOKE.startA) * p;
    out.end = KARAOKE.startB + (KARAOKE.endB - KARAOKE.startB) * p;
    out.lit = 1;
    var glowDur = Math.max(dur * KARAOKE.glowRatio, KARAOKE.glowMin);
    if (e < glowDur)
        out.glow = KARAOKE.glowRem * (1 - bezierEase(e / glowDur));
    if (isFinite(lineEnd) && time > lineEnd) {
        var k = Math.min(1, (time - lineEnd) / KARAOKE.fadeOut);
        out.lit = 1 - bezierEase(k);
        out.glow = 0;
        out.start = KARAOKE.endA;
        out.end = KARAOKE.endB;
    }
    return out;
}

// Scale of the line being sung: 0.95 at its start, 1 after 166 ms.
function lineScale(lineStart, time) {
    if (!isFinite(lineStart))
        return 1;
    var k = (Number(time) - lineStart) / KARAOKE.lineScaleSecs;
    if (!isFinite(k) || k <= 0)
        return KARAOKE.lineScaleFrom;
    if (k >= 1)
        return 1;
    return KARAOKE.lineScaleFrom + (1 - KARAOKE.lineScaleFrom) * bezierEase(k);
}

function easeInOut(x) {
    return bezierEase(x, 0.42, 0, 0.58, 1);
}

function easeOut(x) {
    return bezierEase(x, 0, 0, 0.58, 1);
}

// Per-letter wave timing on Aeri's swipe ramp: [delay, duration] in seconds.
function letterWave(index, count, dur) {
    var float = KARAOKE.waveSecs;
    var sd = dur * KARAOKE.swipeRatio;
    if (sd <= 0 || count <= 0)
        return [0, float];
    var lead = dur * KARAOKE.swipeLead;
    var rise = float * KARAOKE.waveCrestRatio;
    var begin = Math.max(0, Math.min(sd, sd * ((index / count) - KARAOKE.startB) / (KARAOKE.endB - KARAOKE.startB)));
    var finish = Math.max(0, Math.min(sd, sd * (((index + 1) / count) - KARAOKE.startA) / (KARAOKE.endA - KARAOKE.startA)));
    var d = Math.max(0.001, finish - begin);
    var touched = begin - lead;
    var lit = touched + d;
    if (lit - rise > touched)
        return [touched, (lit - touched) / KARAOKE.waveCrestRatio];
    return [lit - rise, float];
}

// Letter float: lift in em and scale at `e` seconds into its word.
function letterFloat(e, wave, longWord) {
    var p = (e - wave[0]) / wave[1];
    if (p < 0)
        return { lift: 0, scale: KARAOKE.waveRestScale };
    if (p > 1)
        p = 1;
    var peak = longWord ? KARAOKE.waveEmphasis : 1;
    if (p < KARAOKE.waveCrestRatio) {
        var k = easeInOut(p / KARAOKE.waveCrestRatio);
        return {
            lift: KARAOKE.waveCrest * k,
            scale: KARAOKE.waveRestScale + (peak - KARAOKE.waveRestScale) * k
        };
    }
    var k2 = easeOut((p - KARAOKE.waveCrestRatio) / (1 - KARAOKE.waveCrestRatio));
    return {
        lift: KARAOKE.waveCrest + (KARAOKE.waveSettle - KARAOKE.waveCrest) * k2,
        scale: peak + (1 - peak) * k2
    };
}

// Sideways pop of a word group: tx in em and horizontal scale.
function wordWobble(e) {
    if (!KARAOKE.wobble || !(e >= 0 && e < KARAOKE.wobbleSecs))
        return { tx: 0, sx: 1 };
    var p = bezierEase(e / KARAOKE.wobbleSecs);
    var peakTx = 0.05;
    var peakSx = 1.025;
    if (p < 0.125) {
        var k = p / 0.125;
        return { tx: peakTx * k, sx: 1 + (peakSx - 1) * k };
    }
    if (p < 0.75) {
        var k2 = easeInOut((p - 0.125) / 0.625);
        return { tx: peakTx * (1 - k2), sx: peakSx + (1 - peakSx) * k2 };
    }
    return { tx: 0, sx: 1 };
}

// Word bump: lift in em, scale, and sideways shift in em.
function wordBounce(e, dur) {
    if (!KARAOKE.bounceEnabled || e < 0)
        return { lift: 0, scale: 1, side: 0 };
    var secs = Math.max(0.01, KARAOKE.bounceSecs + Math.max(0, dur) * KARAOKE.bounceDurRatio);
    var p = Math.min(1, e / secs);
    var shape = KARAOKE.bounceSpring ? Math.sin(p * Math.PI * 1.5) * (1 - p) * 1.4 : Math.sin(p * Math.PI);
    return {
        lift: KARAOKE.bounceSettle * p + KARAOKE.bounceLift * shape,
        scale: 1 + (KARAOKE.bounceScale - 1) * Math.max(0, shape),
        side: KARAOKE.bounceSideEm * Math.sin(p * Math.PI)
    };
}

// Unsung words rest `risePx` low and glide up over riseSecs once the word starts.
// Returns a 0..1 fraction of risePx (1 = still low, 0 = at rest).
function wordRise(e, dur) {
    if (!KARAOKE.riseEnabled)
        return 0;
    var secs = Math.max(0.01, KARAOKE.riseSecs + Math.max(0, dur) * KARAOKE.riseRatio);
    var k = Math.max(0, Math.min(1, Math.max(0, e) / secs));
    return 1 - bezierEase(k);
}

function lettersOf(text) {
    var s = String(text || "");
    if (typeof Array.from === "function")
        return Array.from(s);
    return s.split("");
}

// Shared constant masks keep the QML gradient bindings from refreshing on frames where a
// letter stays fully dark or fully lit.
var MASK_DARK = [0, 0, 0.33, 0, 0.66, 0, 1, 0];
var MASK_LIT = [0, 1, 0.33, 1, 0.66, 1, 1, 1];

// Mask stops for a word's lit copy: [pos0, alpha0, pos1, alpha1, pos2, alpha2, pos3, alpha3].
// Lit left of `start`, soft edge to `end`; mirrored when the text reads right to left.
function sweepMask(start, end, rtl) {
    var a = Number(start);
    var b = Number(end);
    if (!isFinite(a))
        a = KARAOKE.startA;
    if (!isFinite(b))
        b = KARAOKE.startB;
    if (b <= a)
        b = a + 0.0001;
    if (b <= 0)
        return MASK_DARK;
    if (a >= 1)
        return MASK_LIT;
    if (!rtl)
        return [0, 1, Math.max(0, Math.min(1, a)), 1, Math.max(0, Math.min(1, b)), 0, 1, 0];
    return [0, 0, Math.max(0, Math.min(1, 1 - b)), 0, Math.max(0, Math.min(1, 1 - a)), 1, 1, 1];
}

// Rows for the overlay: previous, current, next. Gaps are returned as "".
function rowsForIndex(lines, index) {
    var n = lines ? lines.length : 0;
    function at(i) {
        return i >= 0 && i < n ? lines[i].text : "";
    }
    if (index < 0)
        return { previous: "", current: "", next: at(0) };
    return { previous: at(index - 1), current: at(index), next: at(index + 1) };
}

// Decides what the desktop overlay shows. Input fields:
//   hasPlayer, covered      - a player exists; a tiled/fullscreen window covers the desktop
//   playback                - "playing" | "paused" | "stopped"
//   pauseGrace              - true for ~1.5 s after a pause, so a quick pause does not flicker
//   status                  - "idle" | "loading" | "synced" | "plain" | "instrumental" | "none"
//   loadingDelayPassed      - loading has lasted long enough (~400 ms) to be worth showing
//   lines, index            - timed lines and the current index (synced only)
// Returns { visible, mode } where mode is "hidden" | "loading" | "lyrics" | "notes".
function overlayState(s) {
    var hidden = { visible: false, mode: "hidden" };
    if (!s || !s.hasPlayer || s.covered)
        return hidden;
    var playback = s.playback || "stopped";
    if (playback === "stopped")
        return hidden;
    var playing = playback === "playing";
    if (!playing && !s.pauseGrace)
        return hidden;

    switch (s.status) {
    case "loading":
        return playing && s.loadingDelayPassed ? { visible: true, mode: "loading" } : hidden;
    case "instrumental":
    case "plain":
    case "none":
        return { visible: true, mode: "notes" };
    case "synced": {
        var lines = s.lines || [];
        if (lines.length === 0)
            return hidden;
        var idx = typeof s.index === "number" ? s.index : -1;
        if (idx < 0) {
            var firstStart = lines[0].time + (Number(s.offset) || 0);
            return firstStart >= INTRO_NOTES_MIN_SECONDS ? { visible: true, mode: "notes" } : { visible: true, mode: "lyrics" };
        }
        if (idx >= lines.length)
            return hidden;
        if (!lines[idx].text)
            return { visible: true, mode: "notes" };
        return { visible: true, mode: "lyrics" };
    }
    default:
        return hidden;
    }
}
