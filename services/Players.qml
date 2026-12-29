pragma Singleton

import QtQml
import Quickshell
import Quickshell.Services.Mpris
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components.misc

Singleton {
    id: root

    readonly property list<MprisPlayer> list: Mpris.players.values
    readonly property list<MprisPlayer> selectable: list.filter(p => !isIgnored(p))
    readonly property MprisPlayer active: chooseActive()
    property alias manualActive: props.manualActive

    // Dedup key for progressive metadata (e.g. mpv-mpris/yt-dlp player fills title then artist later).
    property string lastNowPlayingKey: ""

    function getIdentity(player: MprisPlayer): string {
        if (!player)
            return "";
        const alias = GlobalConfig.services.playerAliases.values.find(a => a.from === player.identity);
        return alias?.to ?? player.identity;
    }

    function hasTrack(player: MprisPlayer): bool {
        return !!player && String(player.trackTitle ?? "").trim().length > 0;
    }

    function isPlaying(player: MprisPlayer): bool {
        return !!player && (player.isPlaying || player.playbackState === MprisPlaybackState.Playing);
    }

    // Stop means "stop and go back to the start". Some players (Aeri/ytm-rs)
    // map MPRIS Stop to pause and keep the position, and ignore SetPosition
    // while paused, so rewind while still playing and then stop.
    function stop(player: MprisPlayer): void {
        if (!player)
            return;
        if (player.positionSupported && (player.canSeek || player.canControl) && player.position > 0)
            player.position = 0;
        player.stop();
    }

    // Super+Shift+End dismisses the source. Browser players share an application
    // with unrelated tabs, so end only the media session there.
    function endSource(player: MprisPlayer): void {
        if (!player)
            return;
        const source = [player.dbusName, player.desktopEntry, player.identity].join(" ");
        const browser = /brave|chrom(e|ium)|firefox|librewolf|vivaldi|opera|msedge|microsoft-edge|zen-browser/i.test(source);
        if (player.canQuit && !browser && (isPlaying(player) || hasTrack(player)))
            player.quit();
        else
            root.stop(player);
    }

    // Chat apps expose voice messages and calls as media players. Do not treat them as music.
    function isIgnored(player: MprisPlayer): bool {
        if (!player)
            return true;
        const identity = String(player.identity ?? "");
        if (/whatsapp/i.test(identity))
            return true;
        const meta = player.metadata ?? ({});
        const url = String(meta["xesam:url"] ?? "");
        if (/^https?:\/\/([\w-]+\.)*whatsapp\.com(:\d+)?(\/|$)/i.test(url))
            return true;
        const title = String(player.trackTitle ?? "").trim();
        if (/^\(\d+\)\s*whatsapp/i.test(title) || /^whatsapp(\s+web)?$/i.test(title))
            return true;
        if (/whatsapp/i.test(String(player.trackArtist ?? "")))
            return true;
        return false;
    }

    function playerScore(player: MprisPlayer): int {
        if (!player || isIgnored(player) || !hasTrack(player) || !isPlaying(player))
            return -1;
        let score = 1;
        if (player === props.manualActive)
            score += 1000;
        if (getIdentity(player) === GlobalConfig.services.defaultPlayer)
            score += 100;
        if (String(player.trackArtist ?? "").trim().length > 0)
            score += 20;
        const length = Number(player.length ?? 0);
        if (length > 0 && length < 2147483647)
            score += 10;
        if (player.canGoPrevious || player.canGoNext)
            score += 5;
        if (player.trackArtUrl)
            score += 5;
        return score;
    }

    function chooseActive(): MprisPlayer {
        // Follow the player that is actually playing music, not the first player in the list.
        let best = null;
        let bestScore = 0;
        for (const p of list) {
            const s = playerScore(p);
            if (s > bestScore) {
                best = p;
                bestScore = s;
            }
        }
        if (best)
            return best;

        const manual = props.manualActive;
        if (manual && list.includes(manual) && !isIgnored(manual))
            return manual;
        const def = list.find(p => !isIgnored(p) && getIdentity(p) === GlobalConfig.services.defaultPlayer);
        if (def)
            return def;
        return list.find(p => !isIgnored(p) && hasTrack(p)) ?? list.find(p => !isIgnored(p)) ?? null;
    }

    onListChanged: {
        if (props.manualActive && !list.includes(props.manualActive))
            props.manualActive = null;
    }

    function getArtUrl(player: MprisPlayer): string {
        if (!player)
            return "";
        if (player.trackArtUrl)
            return player.trackArtUrl;

        const url = player.metadata["xesam:url"] ?? "";
        if (url.startsWith("https://www.youtube.com/watch")) {
            // Fallback for youtube
            const id = url.match(/[?&]v=([\w-]{11})/)?.[1];
            return id ? `https://img.youtube.com/vi/${id}/hqdefault.jpg` : "";
        }
        return "";
    }

    // Quickshell only emits postTrackChanged when trackid/url/title change, so late
    // artist updates (common with mpv-mpris + yt-dlp player) never retrigger it. Watch
    // title/artist too and toast once both are usable.
    function maybeToastNowPlaying(): void {
        if (!GlobalConfig.utilities.toasts.nowPlaying)
            return;

        const player = root.active;
        if (!player)
            return;

        const title = player.trackTitle ?? "";
        const artist = player.trackArtist ?? "";
        if (!title || !artist)
            return;

        const key = `${getIdentity(player)}\0${player.uniqueId}\0${title}\0${artist}`;
        if (key === lastNowPlayingKey)
            return;

        lastNowPlayingKey = key;
        Toaster.toast(Tr.tr("Now playing"), Tr.trCtx("%1 - %2", "track artist and title").arg(artist).arg(title), "music_note");
    }

    onActiveChanged: lastNowPlayingKey = ""

    Connections {
        function onPostTrackChanged(): void {
            root.maybeToastNowPlaying();
        }

        function onTrackTitleChanged(): void {
            root.maybeToastNowPlaying();
        }

        function onTrackArtistChanged(): void {
            root.maybeToastNowPlaying();
        }

        target: root.active
    }

    PersistentProperties {
        id: props

        property MprisPlayer manualActive

        reloadableId: "players"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaToggle"
        description: "Toggle media playback"
        onPressed: {
            const active = root.active;
            if (active && active.canTogglePlaying)
                active.togglePlaying();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaPrev"
        description: "Previous track"
        onPressed: {
            const active = root.active;
            if (active && active.canGoPrevious)
                active.previous();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaNext"
        description: "Next track"
        onPressed: {
            const active = root.active;
            if (active && active.canGoNext)
                active.next();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaStop"
        description: "Stop media playback"
        onPressed: root.stop(root.active)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaEndSource"
        description: "End the active media source"
        onPressed: root.endSource(root.active)
    }

    InternalIpc.Handler {
        function getActive(prop: string): string {
            const active = root.active;
            return active ? active[prop] ?? "Invalid property" : "No active player";
        }

        function list(): string {
            return root.list.map(p => root.getIdentity(p)).join("\n");
        }

        function play(): void {
            const active = root.active;
            if (active?.canPlay)
                active.play();
        }

        function pause(): void {
            const active = root.active;
            if (active?.canPause)
                active.pause();
        }

        function playPause(): void {
            const active = root.active;
            if (active?.canTogglePlaying)
                active.togglePlaying();
        }

        function previous(): void {
            const active = root.active;
            if (active?.canGoPrevious)
                active.previous();
        }

        function next(): void {
            const active = root.active;
            if (active?.canGoNext)
                active.next();
        }

        function stop(): void {
            root.stop(root.active);
        }

        target: "mpris"
    }
}
