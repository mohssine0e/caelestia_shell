pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import "../../utils/scripts/lyrics.js" as Logic

// A fixed pool of rows moves through the singing position. The same glyphs
// stay on screen from preview through highlight and fade, including on seeks.
Item {
    id: root

    required property ShellScreen screen

    readonly property var player: LyricsSource.player
    readonly property var screenState: ShellState.forScreen(root.screen)
    readonly property bool lyricsOverlayEnabled: root.screenState?.lyricsOverlayEnabled ?? true
    readonly property bool musicVisualizerEnabled: root.screenState?.musicVisualizerEnabled ?? true
    readonly property string playback: LyricsSource.playback
    readonly property string status: LyricsSource.status
    // Follow the desktop clock's contrast choice, including its wallpaper inversion.
    readonly property bool useContainers: (Colours.mode === ColoursImpl.Light) !== Config.background.desktopClock.invertColors
    readonly property color sungColor: useContainers ? Colours.palette.primaryContainer : Colours.palette.primary
    readonly property color previewColor: useContainers ? Colours.palette.secondaryContainer : Colours.palette.secondary

    // A tiled or fullscreen window on this monitor covers the desktop.
    readonly property bool covered: {
        const mon = root.screen ? Hypr.monitorFor(root.screen) : null;
        if (!mon || !mon.activeWorkspace || !mon.activeWorkspace.toplevels)
            return false;
        const toplevels = mon.activeWorkspace.toplevels.values;
        if (!toplevels || toplevels.length === 0)
            return false;
        return toplevels.some(t => {
            const ipc = t.lastIpcObject;
            return ipc && ((ipc.fullscreen ?? 0) !== 0 || !ipc.floating);
        });
    }

    property bool pauseGrace: false
    property bool loadingDelayPassed: false
    readonly property var lines: LyricsSource.lines
    readonly property bool synced: status === "synced" && lines.length > 0
    readonly property bool timedWords: synced && lines.some(line => line.words?.length > 0)
    readonly property real lead: timedWords ? Logic.KARAOKE.wordOffset : Logic.KARAOKE.lineOffset
    readonly property real rate: player?.rate > 0 ? player.rate : 1
    property var timeline: null
    property real fallbackPosition: 0
    readonly property real position: timeline ? timeline.position : fallbackPosition
    readonly property real shift: lead - LyricsSource.offset
    readonly property real playTime: position + shift
    readonly property int currentIndex: !synced ? -1 : timeline ? timeline.lineIndex : Logic.indexAtTime(lines, playTime)
    readonly property var overlay: LyricsSource.overlayState({
        hasPlayer: !!player,
        covered: covered,
        playback: playback,
        pauseGrace: pauseGrace,
        status: status,
        loadingDelayPassed: loadingDelayPassed,
        lines: lines,
        index: currentIndex,
        offset: LyricsSource.offset
    })
    readonly property bool lyricsShown: overlay.visible && lyricsOverlayEnabled
    readonly property bool visualiserShown: overlay.visible && musicVisualizerEnabled
    readonly property bool tracking: lyricsShown && synced && playback === "playing"
    // Resolve once, without making an older installed plugin prevent shell startup.
    readonly property var nativeLine: GraphicsInfo.api === GraphicsInfo.Software ? null
        : Qt.createComponent("Caelestia.Components", "LyricsRenderer", Component.PreferSynchronous, root)
    readonly property real cursor: !synced ? -1 : timeline ? timeline.cursor : Logic.scrollPhase(lines, currentIndex, playTime)
    readonly property int base: Math.floor(cursor)
    readonly property real travel: cursor - base

    implicitWidth: Math.min(920, screen.width * 0.8)
    implicitHeight: 190
    opacity: lyricsShown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { Anim { type: Anim.DefaultEffects } }

    function syncPosition(reset = false) {
        const sampled = player ? Number(player.position) || 0 : 0;
        if (!timeline)
            fallbackPosition = sampled;
        else if (reset)
            timeline.reset(lines.map(line => line.time), sampled, shift);
        else
            timeline.seek(sampled, shift);
    }

    // Visibility depends on the current line. Avoid writing its playhead
    // while Qt is still evaluating the overlay or tracking bindings.
    onTrackingChanged: {
        if (tracking)
            Qt.callLater(root.syncPosition);
    }
    onPlayerChanged: syncPosition()
    onLinesChanged: syncPosition(true)
    onShiftChanged: {
        if (timeline)
            timeline.seek(position, shift);
    }
    onPlaybackChanged: {
        pauseGrace = playback === "paused";
        pauseGraceTimer.running = pauseGrace;
        syncPosition();
    }
    onStatusChanged: {
        loadingDelayPassed = false;
        loadingDelay.running = status === "loading";
    }
    Component.onCompleted: {
        const component = Qt.createComponent("Caelestia.Components", "LyricsClock", Component.PreferSynchronous, root);
        if (component?.status === Component.Ready)
            timeline = component.createObject(root);
        syncPosition(true);
    }

    Timer {
        id: pauseGraceTimer
        interval: 1500
        onTriggered: root.pauseGrace = false
    }

    Timer {
        id: loadingDelay
        interval: 400
        onTriggered: root.loadingDelayPassed = true
    }

    // Plain lines and instrumental gaps can sleep between transitions. Wake
    // slightly early, and sample periodically for players without seek signals.
    readonly property real untilNext: synced && currentIndex + 1 < lines.length
        ? lines[currentIndex + 1].time - playTime : Infinity
    readonly property real effectsEnd: Logic.effectsEnd(lines[currentIndex]?.words)
    FrameAnimation {
        id: clock
        running: root.tracking && (root.travel > 0 || root.untilNext <= 0.55 || root.playTime <= root.effectsEnd)
        onTriggered: {
            if (root.timeline)
                root.timeline.advance(root.player.position, frameTime, root.rate);
            else
                root.fallbackPosition = Logic.advanceClock(root.position, root.player.position, frameTime, root.rate);
        }
    }

    Timer {
        interval: Math.max(16, Math.min(500, (root.untilNext - 0.52) * 1000 / root.rate))
        running: root.tracking && !clock.running
        repeat: true
        onTriggered: root.syncPosition()
    }

    Connections {
        target: root.player
        ignoreUnknownSignals: true
        function onPositionChanged() {
            if (root.lyricsShown && (!clock.running || Math.abs(root.player.position - root.position) > 0.25))
                root.syncPosition();
        }
    }

    // Slots are previous, current, next and incoming. Rotate only the row that
    // has left the viewport. Measure both endpoints before moving wrapped lines.
    readonly property int head: (base + 3) % 4
    readonly property var ordered: pool.count === 4
        ? [0, 1, 2, 3].map(i => pool.itemAt((head + i) % 4)) : []

    function rowScale(distance: int): real {
        return distance === 0 ? 1 : 0.95;
    }

    function rowOpacity(slot: int, active: int): real {
        const distance = slot - active;
        if (distance === 0)
            return 1;
        if (ordered[active]?.translation.length || ordered[slot]?.translation.length)
            return 0;
        if (distance < 0 && (ordered[active]?.notes || ordered[slot]?.notes))
            return 0;
        return distance === 1 ? 0.76 : distance === -1 ? 0.48 : 0;
    }

    function centers(active: int): var {
        if (ordered.length !== 4)
            return [0, 0, 0, 0];
        const half = ordered.map((row, i) => row.height * rowScale(i - active) / 2);
        const gap = 9;
        const y = [];
        const bottom = height - (credit.visible ? credit.implicitHeight + gap : 0);
        y[active] = bottom - half[active] - (ordered[active].translation.length ? 0 : 2 * half[active + 1] + gap);
        for (let i = active - 1; i >= 0; --i)
            y[i] = y[i + 1] - half[i + 1] - gap - half[i];
        for (let i = active + 1; i < 4; ++i)
            y[i] = y[i - 1] + half[i - 1] + gap + half[i];
        return y;
    }
    readonly property var fromY: centers(1)
    readonly property var toY: centers(2)

    Repeater {
        id: pool
        model: root.synced && root.visible ? 4 : 0

        DesktopLyricLine {
            required property int index
            readonly property int slot: (index - root.head + 4) % 4
            readonly property int lineIndex: root.base + slot - 1
            readonly property bool intro: lineIndex === -1 && root.lines[0]?.time + LyricsSource.offset >= Logic.INTRO_NOTES_MIN_SECONDS
            readonly property int distance: slot - 1
            readonly property real progress: Logic.rowProgress(root.travel, slot)

            function blend(a: real, b: real): real {
                return a + progress * (b - a);
            }

            renderer: root.nativeLine
            accent: root.sungColor
            ink: root.previewColor
            width: root.width
            line: root.lines[lineIndex] ?? null
            lineEnd: line ? LyricsSource.lineEndForIndex(lineIndex) : NaN
            translation: line?.text ? LyricsSource.translationForIndex(lineIndex) : ""
            notes: intro || (!!line && !line.text)
            playing: root.tracking
            now: root.playTime
            y: blend(root.fromY[slot], root.toY[slot]) - height / 2
            scale: blend(root.rowScale(distance), root.rowScale(distance - 1))
            opacity: blend(root.rowOpacity(slot, 1), root.rowOpacity(slot, 2))
            visible: opacity > 0 && (notes || !!line)
        }
    }

    StyledText {
        id: credit
        visible: root.synced && text.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        text: LyricsSource.unisonCredit
        textFormat: Text.StyledText
        color: root.previewColor
        linkColor: color
        opacity: 0.72
        font.pixelSize: 12
        onLinkActivated: link => Qt.openUrlExternally(link)
    }

    StyledText {
        visible: root.overlay.mode === "loading"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        text: qsTr("Loading lyrics…")
        color: root.previewColor
    }

    DancingNotes {
        visible: !root.synced && root.overlay.mode === "notes"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        running: visible && root.lyricsShown && root.playback === "playing"
        noteColor: root.sungColor
        noteSize: 18
    }
}
