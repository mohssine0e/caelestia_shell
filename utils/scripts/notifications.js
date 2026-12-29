.pragma library

const burstMs = 10000;
const repeatMs = 30000;
const pauseMs = 3600000;
const maxApps = 64;

function appKey(name) {
    return (name || "").trim().toLowerCase();
}

// Keep progress, persistent and urgent messages individually visible.
function fingerprint(n, critical) {
    if (n.urgency === critical || n.resident || n.hints?.value != null || n.progress >= 0)
        return "";
    if ((!n.summary && !n.body) || (n.summary || "").length + (n.body || "").length > 4096)
        return "";
    return JSON.stringify([n.urgency, n.summary, n.body]);
}

// Only offered popups consume a slot. Never hold a notification QObject here.
function offer(recent, paused, n, critical, now) {
    const app = appKey(n.appName) || appKey(n.desktopEntry);
    if (n.urgency === critical || !app)
        return true;
    if (paused.get(app) > now)
        return false;

    const entries = (recent.get(app) || []).filter(e => now >= e.at && now - e.at < repeatMs);
    const key = fingerprint(n, critical);
    if ((key && entries.some(e => e.key === key)) || entries.filter(e => now - e.at < burstMs).length >= 3)
        return false;

    entries.push({ at: now, key });
    recent.delete(app);
    if (recent.size >= maxApps)
        recent.delete(recent.keys().next().value);
    recent.set(app, entries);
    return true;
}

function preview(notifs, limit, critical) {
    const rows = [];
    const repeats = [];
    const positions = new Map();
    for (const n of notifs) {
        if (!n)
            continue;
        const key = fingerprint(n, critical);
        if (key && positions.has(key)) {
            repeats[positions.get(key)]++;
        } else if (rows.length < limit) {
            if (key)
                positions.set(key, rows.length);
            rows.push(n);
            repeats.push(1);
        }
    }
    return { rows, repeats };
}
