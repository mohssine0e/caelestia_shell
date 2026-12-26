pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Caelestia
import qs.components
import qs.services
import "../../utils/scripts/lyrics.js" as Logic

// Desktop lyrics overlay: current and next line under the visualiser.
//
// Lines, timing and the per-track offset come from LyricsSource, the same source as the
// dashboard media tab. Visibility follows playback like the visualiser: hidden at once on stop,
// faded out 1.5 s after a pause (a quick pause does not flicker), cleared when the player closes.
//
// On forward line advancement, a smooth vertical conveyor roll-up glides lines upward
// without flickering or blank intervals: the active line glides upward and fades out, the
// upcoming line glides into the center expanding to primary prominence, and the incoming
// next line rolls in smoothly from below.
Item {
    id: root

    required property ShellScreen screen

    readonly property var player: LyricsSource.player
    readonly property var screenState: ShellState.forScreen(root.screen)
    readonly property bool lyricsOverlayEnabled: root.screenState?.lyricsOverlayEnabled ?? true
    readonly property bool musicVisualizerEnabled: root.screenState?.musicVisualizerEnabled ?? true
    readonly property string playback: LyricsSource.playback
    readonly property string status: LyricsSource.status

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
    property int currentIndex: -1
    property bool rolling: false
    readonly property bool translationOn: LyricsSource.translationActive
    readonly property bool translationRow: root.translationOn && !root.rolling
        && root.mode === "lyrics" && root.currentIndex >= 0
    readonly property real translationScale: 0.88
    readonly property real translationOpacity: 0.86

    readonly property var overlay: LyricsSource.overlayState({
        "hasPlayer": !!root.player,
        "covered": root.covered,
        "playback": root.playback,
        "pauseGrace": root.pauseGrace,
        "status": root.status,
        "loadingDelayPassed": root.loadingDelayPassed,
        "lines": LyricsSource.lines,
        "index": root.currentIndex,
        "offset": LyricsSource.offset
    })
    readonly property bool lyricsShown: root.overlay.visible && root.lyricsOverlayEnabled
    // The visualiser follows the same visibility decision; overlayState never returns
    // its own visualiser flag, so reusing `visible` keeps the two overlays in sync.
    readonly property bool visualiserShown: root.overlay.visible && root.musicVisualizerEnabled
    readonly property string mode: root.overlay.mode

    // Lyrics conveyor strings:
    // Item 1: Current line (at yCenter in steady state)
    // Item 2: Next line (at yNext in steady state)
    // Item 3: Incoming next line (at yNext + rowStep in steady state)
    property string textCurr: ""
    property string textNext: ""
    property string textIn: ""
    // Word timing of the lines shown on row 1 and row 2 (empty for line-synced lyrics).
    property var wordsCurr: []
    property var wordsNext: []
    property int lineCurr: -1
    property int lineNext: -1
    // Cached line times so the frame loop reads numbers instead of searching the line list.
    property real lineCurrStart: NaN
    property real lineCurrEnd: NaN
    property real lineNextStart: NaN
    property real lineNextEnd: NaN
    // Song clock for karaoke: player position minus offset plus the Better Lyrics lead
    // (150 ms for word-synced lyrics, 115 ms for line-synced ones).
    property real playTime: 0

    property real rollProgress: 0.0

    // Unified font for clean, compact Arabic and Latin rendering (install ttf-ibm-plex on Arch)
    readonly property bool arabic: LyricsSource.arabic
    readonly property string fontFamily: "IBM Plex Sans Arabic"
    readonly property int sidePixelSize: root.arabic ? 14 : 15
    readonly property int mainPixelSize: root.arabic ? 17 : 19
    readonly property real mainLineHeight: root.arabic ? 0.98 : 1.15
    readonly property real scaleSide: root.sidePixelSize / root.mainPixelSize

    FontMetrics {
        id: sideMetrics

        font.family: root.fontFamily
        font.pixelSize: root.sidePixelSize
        font.weight: Font.Normal
    }

    FontMetrics {
        id: mainMetrics

        font.family: root.fontFamily
        font.pixelSize: root.mainPixelSize
        font.weight: Font.Medium
    }

    // Geometry calculations for 2-row conveyor roll (current + next)
    readonly property real sideHeight: Math.ceil((sideMetrics.ascent + sideMetrics.descent) * (root.arabic ? 0.95 : 1.0))
    readonly property real singleLineMainHeight: Math.ceil((mainMetrics.ascent + mainMetrics.descent) * root.mainLineHeight)
    readonly property real mainHeight: mainTextMeasure.lineCount > 1
        ? Math.max(singleLineMainHeight, mainTextMeasure.implicitHeight)
        : singleLineMainHeight
    readonly property real rowSpacing: root.arabic ? 1 : 3
    readonly property real rowStep: (sideHeight + mainHeight) / 2 + rowSpacing

    readonly property real yCenter: mainHeight / 2
    readonly property real yNext: yCenter + rowStep
    readonly property real shiftY: root.rollProgress * root.rowStep

    implicitWidth: Math.min(900, root.screen.width * 0.8)
    implicitHeight: Math.ceil(mainHeight + sideHeight + rowSpacing)

    function lerpColor(c1: color, c2: color, p: real): color {
        return Qt.rgba(
            c1.r + (c2.r - c1.r) * p,
            c1.g + (c2.g - c1.g) * p,
            c1.b + (c2.b - c1.b) * p,
            c1.a + (c2.a - c1.a) * p
        );
    }

    function karaokeLead(): real {
        return root.wordsCurr.length > 0 || root.wordsNext.length > 0 ? Logic.KARAOKE.wordOffset : Logic.KARAOKE.lineOffset;
    }

    function updatePlayTime(): void {
        const p = root.player;
        root.playTime = p ? Number(p.position) - LyricsSource.offset + root.karaokeLead() : 0;
    }

    function refreshLineTimes(): void {
        const c = root.lineCurr;
        const n = root.lineNext;
        root.lineCurrStart = c >= 0 ? LyricsSource.lineStartForIndex(c) : NaN;
        root.lineCurrEnd = c >= 0 ? LyricsSource.lineEndForIndex(c) : NaN;
        root.lineNextStart = n >= 0 ? LyricsSource.lineStartForIndex(n) : NaN;
        root.lineNextEnd = n >= 0 ? LyricsSource.lineEndForIndex(n) : NaN;
    }

    function syncImmediate(): void {
        rollAnim.stop();
        root.rolling = false;
        root.rollProgress = 0.0;
        root.lineCurr = root.currentIndex;
        root.lineNext = root.currentIndex + 1;
        root.refreshLineTimes();
        root.updatePlayTime();

        if (root.mode === "loading") {
            root.textCurr = qsTr("Loading lyrics…");
            root.textNext = "";
            root.textIn = "";
            root.wordsCurr = [];
            root.wordsNext = [];
            return;
        }

        if (root.mode !== "lyrics" && root.mode !== "notes") {
            root.textCurr = "";
            root.textNext = "";
            root.textIn = "";
            root.wordsCurr = [];
            root.wordsNext = [];
            return;
        }

        const r = LyricsSource.rowsForIndex(root.currentIndex);
        root.textCurr = root.currentIndex < 0 ? "" : r.current;
        root.wordsCurr = root.mode === "lyrics" ? LyricsSource.wordsForIndex(root.currentIndex) : [];
        if (root.translationOn && root.currentIndex >= 0) {
            root.textNext = LyricsSource.translationForIndex(root.currentIndex);
            root.wordsNext = [];
        } else {
            root.textNext = r.next;
            root.wordsNext = root.currentIndex + 1 >= 0 ? LyricsSource.wordsForIndex(root.currentIndex + 1) : [];
        }
        root.textIn = "";
    }

    function startRoll(oldIdx: int, newIdx: int): void {
        rollAnim.stop();
        root.rollProgress = 0.0;

        const rOld = LyricsSource.rowsForIndex(oldIdx);
        const rNew = LyricsSource.rowsForIndex(newIdx);

        root.textCurr = oldIdx < 0 ? "" : rOld.current;
        root.textNext = rNew.current;
        root.textIn = root.translationOn ? LyricsSource.translationForIndex(newIdx) : rNew.next;
        root.wordsCurr = LyricsSource.wordsForIndex(oldIdx);
        root.wordsNext = LyricsSource.wordsForIndex(newIdx);
        root.lineCurr = oldIdx;
        root.lineNext = newIdx;
        root.refreshLineTimes();
        root.rolling = true;

        rollAnim.restart();
    }

    function updateIndex(): void {
        const p = root.player;
        const newIdx = p && LyricsSource.status === "synced" ? LyricsSource.indexForTime(p.position) : -1;
        if (newIdx === root.currentIndex)
            return;

        const oldIdx = root.currentIndex;
        root.currentIndex = newIdx;

        if (root.mode === "lyrics" || root.mode === "notes") {
            if (newIdx === oldIdx + 1 && root.lyricsShown) {
                root.startRoll(oldIdx, newIdx);
            } else {
                root.syncImmediate();
            }
        } else {
            root.syncImmediate();
        }
    }

    // Wakes up right when the next line is due (at most every 250 ms, so a seek is caught quickly)
    // instead of polling every 200 ms and switching up to 200 ms late.
    function scheduleTick(): void {
        if (!root.lyricsOverlayEnabled || root.playback !== "playing" || root.status !== "synced" || !root.player) {
            ticker.stop();
            return;
        }
        const ms = LyricsSource.msUntilNextLine(root.player.position);
        ticker.interval = ms < 0 ? 250 : Math.max(16, Math.min(250, Math.ceil(ms) + 5));
        ticker.restart();
    }

    function refresh(): void {
        root.updateIndex();
        root.updatePlayTime();
        root.scheduleTick();
    }

    // Smooth clock for the karaoke word sweep, the glow decay and the line scale-in. It runs at
    // 60 fps only while the active line has word timing, a roll is moving, or the line is still
    // in its 166 ms scale-in; plain line-synced lines use the line ticker instead.
    Timer {
        id: frameTimer

        interval: 16
        repeat: true
        running: root.playback === "playing" && root.lyricsShown && root.mode === "lyrics" && root.status === "synced"
            && (root.wordsCurr.length > 0 || root.rolling
                || (root.lineCurr >= 0 && root.playTime - root.lineCurrStart < 0.2))
        onTriggered: root.updatePlayTime()
    }

    Timer {
        id: ticker

        repeat: false
        onTriggered: root.refresh()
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

    onPlaybackChanged: {
        if (root.playback === "paused") {
            root.pauseGrace = true;
            pauseGraceTimer.restart();
        } else {
            pauseGraceTimer.stop();
            root.pauseGrace = false;
        }
        root.refresh();
    }

    onLyricsOverlayEnabledChanged: {
        if (root.lyricsOverlayEnabled)
            root.syncImmediate();
        root.refresh();
    }

    onStatusChanged: {
        if (root.status === "loading") {
            root.loadingDelayPassed = false;
            loadingDelay.restart();
        } else {
            loadingDelay.stop();
            root.loadingDelayPassed = false;
        }

        root.refresh();
    }

    onModeChanged: root.syncImmediate()

    Connections {
        target: LyricsSource

        function onLinesChanged() {
            root.syncImmediate();
            root.refresh();
        }
        function onTranslationActiveChanged() {
            root.syncImmediate();
            root.refresh();
        }
        function onOffsetChanged() {
            root.refresh();
        }
    }

    // Seeks do not notify; the dashboard calls positionChanged() on its own timers, which lands here.
    Connections {
        target: root.player
        ignoreUnknownSignals: true

        function onPositionChanged() {
            root.updatePlayTime();
            if (!ticker.running)
                root.refresh();
        }
    }

    Component.onCompleted: {
        root.syncImmediate();
        root.refresh();
    }

    opacity: root.lyricsShown ? 1 : 0
    visible: opacity > 0

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    Anim {
        id: rollAnim

        target: root
        property: "rollProgress"
        from: 0.0
        to: 1.0
        type: Anim.Emphasized
        onFinished: {
            root.textCurr = root.textNext;
            root.textNext = root.textIn;
            root.textIn = "";
            root.wordsCurr = root.wordsNext;
            root.lineCurr = root.lineNext;
            const idx = root.currentIndex;
            root.lineNext = idx + 1;
            root.wordsNext = root.translationOn ? [] : LyricsSource.wordsForIndex(idx + 1);
            root.refreshLineTimes();
            root.rollProgress = 0.0;
            root.rolling = false;
        }
    }

    // Invisible text meter to determine dynamic center row height for 1 or 2 lines
    Text {
        id: mainTextMeasure

        visible: false
        width: lyricsViewport.width
        font.family: root.fontFamily
        font.pixelSize: root.mainPixelSize
        font.weight: Font.Medium
        lineHeight: root.mainLineHeight
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        text: root.textCurr
    }

    // Word-by-word karaoke line (ported from Better Lyrics / Aeri): each word has a dim copy
    // under a lit copy. A linear gradient mask with a soft edge sweeps across the word, and
    // the lit copy carries a glow that decays over time. Arabic reads right to left, so its
    // sweep runs from the right.
    component KaraokeLine: Item {
        id: kLine

        property var words: []
        property bool active: true
        readonly property var activeWords: active ? words : []
        property real lineStart: NaN
        property real lineEnd: NaN
        property real nowTime: 0
        property bool rtl: false
        property color dimColor: Colours.palette.m3onSurfaceVariant
        property color litColor: Colours.palette.m3primary

        visible: active

        Text {
            id: lineMeasure

            visible: false
            text: kLine.activeWords.map(w => w.text).join(" ")
            font.family: root.fontFamily
            font.pixelSize: root.mainPixelSize
            font.weight: Font.Medium
        }

        Text {
            id: spaceMeasure

            visible: false
            text: " "
            font.family: root.fontFamily
            font.pixelSize: root.mainPixelSize
            font.weight: Font.Medium
        }

        Flow {
            id: flow

            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round((kLine.height - flow.height) / 2)
            // Extra room for rounded word widths so one line never wraps on a rounding error.
            width: Math.min(kLine.width, Math.max(1, lineMeasure.implicitWidth + Math.ceil(spaceMeasure.implicitWidth) + 16))
            spacing: Math.max(1, Math.ceil(spaceMeasure.implicitWidth))
            layoutDirection: kLine.rtl ? Qt.RightToLeft : Qt.LeftToRight

            Repeater {
                model: kLine.activeWords

                delegate: Item {
                    id: wordItem

                    required property var modelData
                    required property int index
                    readonly property string text: modelData.text
                    readonly property var look: Logic.wordLook(modelData, index + 1 < kLine.activeWords.length ? kLine.activeWords[index + 1].time : NaN, kLine.lineStart, kLine.lineEnd, kLine.nowTime)
                    // Latin-like words split into letters for the wave; Arabic keeps one piece.
                    readonly property bool useLetters: Logic.KARAOKE.letters && !kLine.rtl && !Logic.isArabic(text) && text.length > 0
                    readonly property var chars: useLetters ? Logic.lettersOf(text) : [text]
                    readonly property var bounce: Logic.wordBounce(look.e, look.dur)
                    readonly property var wobble: Logic.wordWobble(look.e)
                    readonly property real rise: Logic.wordRise(look.e, look.dur) * Logic.KARAOKE.risePx
                    readonly property real em: root.mainPixelSize
                    // Layers, masks and glow blur are the costly part. A letter only needs an
                    // effect while its word is still being swept or its glow is still fading;
                    // fully lit, settled letters draw as plain text.
                    readonly property bool litOn: look.lit > 0.001
                    readonly property bool sweeping: litOn && look.start < 1
                    readonly property bool glowing: litOn && look.glow > 0.01
                    readonly property bool fxOn: sweeping || glowing

                    width: measure.implicitWidth
                    height: measure.implicitHeight

                    Text {
                        id: measure

                        visible: false
                        text: wordItem.text
                        font.family: root.fontFamily
                        font.pixelSize: root.mainPixelSize
                        font.weight: Font.Medium
                    }

                    Item {
                        id: wordContent

                        width: wordItem.width
                        height: wordItem.height
                        x: (wordItem.bounce.side + wordItem.wobble.tx) * wordItem.em
                        y: wordItem.rise - wordItem.bounce.lift * wordItem.em
                        scale: wordItem.bounce.scale
                        transformOrigin: Item.Center
                        transform: Scale {
                            xScale: wordItem.wobble.sx
                            origin.x: wordContent.width / 2
                            origin.y: wordContent.height / 2
                        }

                        Row {
                            id: lettersRow

                            anchors.centerIn: parent
                            spacing: 0

                            Repeater {
                                model: wordItem.chars

                                delegate: Item {
                                    id: letterItem

                                    required property string modelData
                                    required property int index
                                    readonly property real count: wordItem.chars.length
                                    readonly property var wave: Logic.letterWave(letterItem.index, letterItem.count, wordItem.look.dur)
                                    readonly property var floatLook: Logic.letterFloat(wordItem.look.e, letterItem.wave, wordItem.look.dur > Logic.KARAOKE.waveLongSecs)
                                    readonly property bool waveOn: wordItem.useLetters && wordItem.look.lit > 0
                                    readonly property var letterMask: Logic.sweepMask(wordItem.look.start * letterItem.count - letterItem.index, wordItem.look.end * letterItem.count - letterItem.index, kLine.rtl)

                                    width: letterMeasure.implicitWidth
                                    height: wordItem.height
                                    y: letterItem.waveOn ? -letterItem.floatLook.lift * wordItem.em : 0
                                    scale: letterItem.waveOn ? letterItem.floatLook.scale : 1.0
                                    transformOrigin: Item.Center

                                    Text {
                                        id: letterMeasure

                                        visible: false
                                        text: letterItem.modelData
                                        font.family: root.fontFamily
                                        font.pixelSize: root.mainPixelSize
                                        font.weight: Font.Medium
                                    }

                                    Text {
                                        id: dimText

                                        anchors.fill: parent
                                        text: letterItem.modelData
                                        color: kLine.dimColor
                                        font.family: root.fontFamily
                                        font.pixelSize: root.mainPixelSize
                                        font.weight: Font.Medium
                                        renderType: Text.NativeRendering
                                        textFormat: Text.PlainText
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }

                                    Text {
                                        id: litText

                                        anchors.fill: parent
                                        text: letterItem.modelData
                                        color: kLine.litColor
                                        font.family: root.fontFamily
                                        font.pixelSize: root.mainPixelSize
                                        font.weight: Font.Medium
                                        renderType: Text.NativeRendering
                                        textFormat: Text.PlainText
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        opacity: wordItem.look.lit
                                        visible: wordItem.litOn
                                        layer.enabled: wordItem.fxOn
                                        layer.effect: MultiEffect {
                                            maskEnabled: wordItem.sweeping
                                            maskSource: letterMaskRect
                                            maskThresholdMin: 0.0
                                            maskThresholdMax: 1.0
                                            maskSpreadAtMin: 0.0
                                            maskSpreadAtMax: 0.0
                                            shadowEnabled: wordItem.glowing
                                            shadowColor: kLine.litColor
                                            shadowOpacity: Math.min(1, wordItem.look.glow * 1.1)
                                            shadowBlur: Math.min(1, wordItem.look.glow * 0.85)
                                            shadowHorizontalOffset: 0
                                            shadowVerticalOffset: 0
                                            blurMax: 24
                                        }
                                    }

                                    Rectangle {
                                        id: letterMaskRect

                                        visible: false
                                        // Only letters of a word being swept need a mask texture.
                                        layer.enabled: wordItem.sweeping
                                        width: letterItem.width
                                        height: letterItem.height
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop {
                                                position: letterItem.letterMask[0]
                                                color: Qt.rgba(1, 1, 1, letterItem.letterMask[1])
                                            }
                                            GradientStop {
                                                position: letterItem.letterMask[2]
                                                color: Qt.rgba(1, 1, 1, letterItem.letterMask[3])
                                            }
                                            GradientStop {
                                                position: letterItem.letterMask[4]
                                                color: Qt.rgba(1, 1, 1, letterItem.letterMask[5])
                                            }
                                            GradientStop {
                                                position: letterItem.letterMask[6]
                                                color: Qt.rgba(1, 1, 1, letterItem.letterMask[7])
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component LyricRow: Item {
        id: rowItem

        property alias text: label.text
        property var words: []
        property bool karaoke: false
        property bool rtl: false
        property real lineStart: NaN
        property real lineEnd: NaN
        property color dimColor: Colours.palette.m3onSurfaceVariant
        property color litColor: Colours.palette.m3primary
        property real targetCenterY: 0
        property real scaleFactor: 1.0
        property color textColor: Colours.palette.m3onSurfaceVariant
        readonly property bool wordMode: rowItem.karaoke && rowItem.words.length > 0

        width: parent.width
        height: root.mainHeight
        y: Math.round(targetCenterY - height / 2)

        KaraokeLine {
            anchors.fill: parent
            active: rowItem.wordMode
            words: rowItem.words
            lineStart: rowItem.lineStart
            lineEnd: rowItem.lineEnd
            nowTime: root.playTime
            rtl: rowItem.rtl
            dimColor: rowItem.dimColor
            litColor: rowItem.litColor
            scale: rowItem.scaleFactor
            transformOrigin: Item.Center
        }

        StyledText {
            id: label

            visible: !rowItem.wordMode
            anchors.centerIn: parent
            width: parent.width
            scale: rowItem.scaleFactor
            color: rowItem.textColor
            font.family: root.fontFamily
            font.pixelSize: root.mainPixelSize
            font.weight: Font.Medium
            lineHeight: root.mainLineHeight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
    }

    Item {
        id: lyricsViewport

        anchors.fill: parent

        // Item 1: Active line at rest; during a roll it is the outgoing line (glides up, fades out)
        LyricRow {
            text: root.textCurr
            words: root.wordsCurr
            karaoke: !root.rolling && root.mode === "lyrics"
            rtl: root.arabic
            lineStart: root.lineCurrStart
            lineEnd: root.lineCurrEnd
            dimColor: Colours.palette.m3onSurfaceVariant
            litColor: Colours.palette.m3primary
            targetCenterY: root.yCenter - root.shiftY
            scaleFactor: root.rolling
                ? 1.0 - root.rollProgress * (1.0 - root.scaleSide)
                : (root.mode === "lyrics" && root.lineCurr >= 0
                    ? Logic.lineScale(root.lineCurrStart, root.playTime)
                    : 1.0)
            opacity: root.mode === "notes" ? 0 : (1.0 - root.rollProgress)
            textColor: root.lerpColor(Colours.palette.m3primary, Colours.palette.m3onSurfaceVariant, root.rollProgress)
            visible: opacity > 0 && (text.length > 0 || words.length > 0)
        }

        // Item 2: Incoming next -> current during a roll (karaoke line), else the next line or
        // the translation of the current line.
        LyricRow {
            text: root.textNext
            words: root.wordsNext
            karaoke: root.rolling && root.mode === "lyrics"
            rtl: root.arabic
            lineStart: root.lineNextStart
            lineEnd: root.lineNextEnd
            dimColor: Colours.palette.m3onSurfaceVariant
            litColor: Colours.palette.m3primary
            targetCenterY: root.yNext - root.shiftY
            scaleFactor: root.translationRow
                ? root.translationScale
                : (root.scaleSide + root.rollProgress * (1.0 - root.scaleSide))
            opacity: root.translationRow
                ? root.translationOpacity
                : (0.55 + root.rollProgress * (1.0 - 0.55))
            textColor: root.translationRow
                ? Colours.palette.m3onSurface
                : (root.mode === "loading"
                    ? Colours.palette.m3onSurfaceVariant
                    : root.lerpColor(Colours.palette.m3onSurfaceVariant, Colours.palette.m3primary, root.rollProgress))
            visible: opacity > 0 && (text.length > 0 || words.length > 0)
        }

        // Item 3: Incoming next line (rolls in smoothly from below)
        LyricRow {
            text: root.textIn
            targetCenterY: (root.yNext + root.rowStep) - root.shiftY
            scaleFactor: root.scaleSide
            opacity: root.rollProgress * 0.55
            textColor: Colours.palette.m3onSurfaceVariant
            visible: opacity > 0 && text.length > 0
        }

        // Instrumental / notes indicator: sits cleanly in the active (top) row above the next-line preview
        DancingNotes {
            id: notesIndicator

            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(root.yCenter - height / 2)
            opacity: root.mode === "notes" ? 0.92 : 0
            scale: root.mode === "notes" ? 1.0 : 0.75
            visible: opacity > 0
            running: root.mode === "notes" && root.lyricsShown && root.playback === "playing"
            noteColor: Colours.palette.m3primary
            noteSize: 18

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            Behavior on scale {
                Anim {
                    type: Anim.Emphasized
                }
            }
        }
    }
}