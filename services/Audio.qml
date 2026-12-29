pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import Caelestia.State

Singleton {
    id: root

    property string previousSinkName: ""
    property string previousSourceName: ""

    property list<PwNode> sinks: []
    property list<PwNode> sources: []
    property list<PwNode> streams: []

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource

    readonly property bool muted: !!sink?.audio?.muted
    readonly property real volume: sink?.audio?.volume ?? 0

    readonly property bool sourceMuted: !!source?.audio?.muted
    readonly property real sourceVolume: source?.audio?.volume ?? 0

    readonly property alias cava: cava
    readonly property alias beatTracker: beatTracker

    function setVolume(newVolume: real): void {
        if (sink?.ready && sink?.audio) {
            sink.audio.muted = false;
            sink.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function incrementVolume(amount: real): void {
        setVolume(volume + (amount || GlobalConfig.services.audioIncrement));
    }

    function decrementVolume(amount: real): void {
        setVolume(volume - (amount || GlobalConfig.services.audioIncrement));
    }

    function setSourceVolume(newVolume: real): void {
        if (source?.ready && source?.audio) {
            source.audio.muted = false;
            source.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function incrementSourceVolume(amount: real): void {
        setSourceVolume(sourceVolume + (amount || GlobalConfig.services.audioIncrement));
    }

    function decrementSourceVolume(amount: real): void {
        setSourceVolume(sourceVolume - (amount || GlobalConfig.services.audioIncrement));
    }

    function setAudioSink(newSink: PwNode): void {
        Pipewire.preferredDefaultAudioSink = newSink;
    }

    function setAudioSource(newSource: PwNode): void {
        Pipewire.preferredDefaultAudioSource = newSource;
    }

    function cycleNextAudioOutput(): void {
        if (sinks.length === 0)
            return;

        const currentIndex = sinks.findIndex(s => s === sink);
        const nextIndex = (currentIndex + 1) % sinks.length;
        setAudioSink(sinks[nextIndex]);
    }

    function setStreamVolume(stream: PwNode, newVolume: real): void {
        if (stream?.ready && stream?.audio) {
            stream.audio.muted = false;
            stream.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function setStreamMuted(stream: PwNode, muted: bool): void {
        if (stream?.ready && stream?.audio) {
            stream.audio.muted = muted;
        }
    }

    function getStreamVolume(stream: PwNode): real {
        return stream?.audio?.volume ?? 0;
    }

    function getStreamMuted(stream: PwNode): bool {
        return !!stream?.audio?.muted;
    }

    function getStreamName(stream: PwNode): string {
        if (!stream)
            return Tr.trCtx("Unknown", "unknown audio stream");
        // Try application name first, then description, then name
        return stream.properties["application.name"] || stream.description || stream.name || Tr.trCtx("Unknown application", "unknown application audio stream");
    }

    function refreshNodes(): void {
        const newSinks = [];
        const newSources = [];
        const newStreams = [];

        for (const node of Pipewire.nodes.values) {
            if (!node.isStream) {
                if (node.isSink)
                    newSinks.push(node);
                else if (node.audio)
                    newSources.push(node);
            } else if (node.audio) {
                newStreams.push(node);
            }
        }

        root.sinks = newSinks;
        root.sources = newSources;
        root.streams = newStreams;

        if (PersistentState.doNotDisturb) {
            root.applyDndMute();
            root.duckPendingStreams();
        }
    }

    // Streams muted by DND: id -> { stream, wasMuted, owned }
    // `owned` is false for streams the user had already muted, so turning DND
    // off does not unmute them.
    property var _dndSaved: ({})

    // Streams briefly ducked for a notification sound while DND is on:
    // id -> { stream, wasMuted }
    property var _duckSaved: ({})

    // App names currently inside the duck window. Kept until duckTimer
    // expires so streams that appear a moment after the notification
    // (browsers lazily create their playback stream) are ducked too.
    property var _duckApps: []

    function _streamId(stream): string {
        return stream ? String(stream.id) : "";
    }

    function _streamText(stream, key): string {
        if (!stream)
            return "";
        const props = stream.properties || {};
        return String(props[key] || "").toLowerCase();
    }

    function _isNotificationStream(stream): bool {
        if (!stream)
            return false;
        const role = root._streamText(stream, "media.role");
        const name = root._streamText(stream, "media.name");
        const app = root._streamText(stream, "application.name");
        const binary = root._streamText(stream, "application.process.binary");
        if (role === "notification" || role === "event" || role === "alert")
            return true;
        if (app.includes("canberra") || app.includes("gsound") || binary.includes("canberra") || binary.includes("gsound"))
            return true;
        if (name.includes("notification") || name.includes("bell") || name.includes("alert") ||
            name.includes("chime") || name.includes("ding"))
            return true;
        return false;
    }

    // Match streams belonging to an app that just sent a desktop notification.
    // Browsers all share Chromium/Gecko audio streams, so map the usual aliases.
    function _streamMatchesApp(stream, appName): bool {
        if (!stream || !appName)
            return false;
        const app = String(appName).trim().toLowerCase();
        if (!app)
            return false;
        const aliases = [app];
        if (app.includes("brave")) aliases.push("brave", "chromium", "chrome");
        if (app.includes("chrome") || app.includes("chromium")) aliases.push("chrome", "chromium", "brave");
        if (app.includes("firefox")) aliases.push("firefox", "zen");

        const fields = [
            root._streamText(stream, "application.name"),
            root._streamText(stream, "client.name"),
            root._streamText(stream, "application.process.binary"),
            root._streamText(stream, "media.name"),
            String(stream.name || "").toLowerCase(),
            String(stream.description || "").toLowerCase()
        ];
        for (const alias of aliases) {
            if (fields.some(f => f.includes(alias)))
                return true;
        }
        return false;
    }

    function applyDndMute(): void {
        if (!PersistentState.doNotDisturb) {
            root.restoreDndMuted();
            return;
        }

        // Drop saved entries for streams that have gone away.
        for (const id in root._dndSaved) {
            if (!root.streams.includes(root._dndSaved[id].stream))
                delete root._dndSaved[id];
        }

        for (const stream of root.streams) {
            if (!stream?.audio || !root._isNotificationStream(stream))
                continue;
            const id = root._streamId(stream);
            if (root._dndSaved[id] === undefined) {
                root._dndSaved[id] = {
                    stream: stream,
                    wasMuted: !!stream.audio.muted,
                    owned: !stream.audio.muted
                };
            }
            if (!stream.audio.muted)
                stream.audio.muted = true;
        }
    }

    function restoreDndMuted(): void {
        for (const id in root._dndSaved) {
            const entry = root._dndSaved[id];
            if (entry?.owned && entry.stream?.audio)
                entry.stream.audio.muted = entry.wasMuted;
        }
        root._dndSaved = ({});
    }

    // Briefly mute streams of the app that just notified us, so its own
    // notification sound (e.g. WhatsApp Web in Brave) is silenced while music
    // or video keeps playing everywhere else.
    function duckNotificationApp(appName: string): void {
        if (!PersistentState.doNotDisturb)
            return;
        const app = String(appName ?? "").trim().toLowerCase();
        if (!app)
            return;

        if (!root._duckApps.includes(app))
            root._duckApps = [...root._duckApps, app];
        root.duckPendingStreams();
        duckTimer.restart();
    }

    // Mute every stream matching any app in the current duck window.
    function duckPendingStreams(): void {
        if (root._duckApps.length === 0)
            return;
        for (const stream of root.streams) {
            if (!stream?.audio)
                continue;
            if (!root._duckApps.some(a => root._streamMatchesApp(stream, a)))
                continue;
            const id = root._streamId(stream);
            if (root._duckSaved[id] === undefined)
                root._duckSaved[id] = { stream: stream, wasMuted: !!stream.audio.muted };
            if (!stream.audio.muted)
                stream.audio.muted = true;
        }
    }

    function restoreDucked(): void {
        for (const id in root._duckSaved) {
            const entry = root._duckSaved[id];
            if (entry?.stream?.audio)
                entry.stream.audio.muted = entry.wasMuted;
        }
        root._duckSaved = ({});
        root._duckApps = [];
    }

    Timer {
        id: duckTimer
        interval: 1500
        repeat: false
        onTriggered: root.restoreDucked()
    }

    // Catch streams whose audio interface becomes ready after they appeared
    // in the node list (short notification sounds otherwise slip through).
    Instantiator {
        model: root.streams

        delegate: Connections {
            required property PwNode modelData

            target: modelData

            function onReadyChanged(): void {
                if (!PersistentState.doNotDisturb)
                    return;
                root.applyDndMute();
                root.duckPendingStreams();
            }

            function onPropertiesChanged(): void {
                if (!PersistentState.doNotDisturb)
                    return;
                root.applyDndMute();
                root.duckPendingStreams();
            }
        }
    }

    Connections {
        function onDoNotDisturbChanged(): void {
            if (PersistentState.doNotDisturb) {
                root.applyDndMute();
            } else {
                root.restoreDndMuted();
                root.restoreDucked();
                duckTimer.stop();
            }
        }

        target: PersistentState
    }

    onSinkChanged: {
        if (!sink?.ready)
            return;

        const newSinkName = sink.description || sink.name || Tr.trCtx("Unknown device", "unknown audio device");

        if (previousSinkName && previousSinkName !== newSinkName && GlobalConfig.utilities.toasts.audioOutputChanged)
            Toaster.toast(Tr.tr("Audio output changed"), Tr.tr("Now using: %1").arg(newSinkName), "volume_up");

        previousSinkName = newSinkName;
    }

    onSourceChanged: {
        if (!source?.ready)
            return;

        const newSourceName = source.description || source.name || Tr.trCtx("Unknown device", "unknown audio device");

        if (previousSourceName && previousSourceName !== newSourceName && GlobalConfig.utilities.toasts.audioInputChanged)
            Toaster.toast(Tr.tr("Audio input changed"), Tr.tr("Now using: %1").arg(newSourceName), "mic");

        previousSourceName = newSourceName;
    }

    // Populate immediately: Pipewire.nodes may already be filled by the time this
    // lazily-loaded singleton is created, so onValuesChanged would never fire.
    Component.onCompleted: {
        refreshNodes();
        previousSinkName = sink?.description || sink?.name || Tr.trCtx("Unknown device", "unknown audio device");
        previousSourceName = source?.description || source?.name || Tr.trCtx("Unknown device", "unknown audio device");
    }

    Connections {
        function onValuesChanged(): void {
            root.refreshNodes();
        }

        target: Pipewire.nodes
    }

    // Always track the current defaults so volume/mute bind even if the lists
    // momentarily lag behind the default node.
    PwObjectTracker {
        objects: [root.sink, root.source, ...root.sinks, ...root.sources, ...root.streams].filter(n => n)
    }

    CavaProvider {
        id: cava

        bars: GlobalConfig.services.visualiserBars
    }

    BeatTracker {
        id: beatTracker
    }

    InternalIpc.Handler {
        function cycleOutput(): void {
            root.cycleNextAudioOutput();
        }

        target: "audio"
    }
}
