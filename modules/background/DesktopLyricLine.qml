pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import "../../utils/scripts/lyrics.js" as Logic

Item {
    id: root

    required property var line
    required property real lineEnd
    required property string translation
    required property bool notes
    required property bool playing
    required property real now
    required property var renderer

    readonly property var words: line?.words ?? []
    readonly property var segmented: words.filter(word => word.parts?.length > 1)
    readonly property real animationTime: segmented.length ? Logic.syllableTime(segmented, now) : now
    readonly property bool timed: words.length > 0
    readonly property string family: "IBM Plex Sans Arabic"
    readonly property int textSize: Logic.isArabic(line?.text) ? 27 : 28
    required property color accent
    required property color ink
    readonly property bool nativeReady: nativeLine.item?.ready ?? false
    readonly property bool fallback: timed && !nativeReady

    implicitHeight: (nativeReady ? nativeLine.item.implicitHeight : timed ? layout.contentHeight : Math.max(32, plain.implicitHeight))
        + (translation.length ? translated.implicitHeight + 2 : 0)

    Loader {
        id: nativeLine
        width: root.width
        active: root.timed && root.renderer?.status === Component.Ready
        sourceComponent: active ? root.renderer : null
        visible: root.nativeReady
        // Older renderers output white glyphs. Tint those until the native
        // shader supports both palette colors directly.
        readonly property bool supportsPalette: !!item && "accentColor" in item
        layer.enabled: visible && !supportsPalette
        layer.effect: MultiEffect {
            colorization: 1
            colorizationColor: root.now < root.line?.time ? root.ink : root.accent
            autoPaddingEnabled: false
        }
        onLoaded: {
            if (supportsPalette) {
                item.accentColor = Qt.binding(() => root.accent);
                item.baseColor = Qt.binding(() => root.ink);
            }
            item.words = Qt.binding(() => root.words);
            item.pixelSize = Qt.binding(() => root.textSize);
            item.lineEnd = Qt.binding(() => root.lineEnd);
            item.playhead = Qt.binding(() => root.animationTime);
        }
    }

    DancingNotes {
        visible: root.notes
        running: visible && root.playing
        anchors.centerIn: parent
        noteColor: root.accent
        noteSize: 18
    }

    Text {
        id: plain
        visible: !root.timed && !root.notes
        width: root.width
        text: root.timed ? "" : root.line?.text ?? ""
        textFormat: Text.PlainText
        font.family: root.family
        font.pixelSize: root.textSize
        font.weight: Font.Bold
        renderType: Text.CurveRendering
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: root.now < root.line?.time ? root.ink : root.accent
    }

    Text {
        id: translated
        visible: text.length > 0
        anchors.bottom: parent.bottom
        width: root.width
        text: root.translation
        textFormat: Text.PlainText
        font.family: root.family
        font.pixelSize: 19
        font.weight: Font.Medium
        renderType: Text.CurveRendering
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: root.ink
        opacity: 0.85
    }

    // Query inside direction marks so Qt returns the word's leading edge,
    // not the preceding space's cursor at an Arabic/Latin boundary.
    readonly property string paragraph: fallback ? words.map(word => {
        const mark = Logic.isArabic(word.text) ? "\u200f" : "\u200e";
        return mark + word.text + mark;
    }).join(" ") : ""

    TextEdit {
        id: layout
        visible: false
        readOnly: true
        width: root.width
        text: root.paragraph
        textFormat: TextEdit.PlainText
        font: plain.font
        renderType: TextEdit.CurveRendering
        horizontalAlignment: TextEdit.AlignHCenter
        wrapMode: TextEdit.WordWrap
    }

    readonly property var positions: {
        if (!fallback || !layout.contentHeight || !layout.width || layout.text !== paragraph || layout.length !== paragraph.length)
            return [];
        let offset = 1;
        return words.map(word => {
            if (offset + word.text.length >= layout.length)
                return Qt.rect(0, 0, 0, 0);
            const rect = layout.positionToRectangle(offset);
            offset += word.text.length + 3;
            return rect;
        });
    }

    Repeater {
        model: root.fallback ? root.words : []

        delegate: Item {
            id: word

            required property int index
            required property var modelData
            readonly property rect box: root.positions[index] ?? Qt.rect(0, 0, 0, 0)
            readonly property bool rtl: Logic.isArabic(modelData.text)
            readonly property real nextTime: root.words[index + 1]?.time ?? NaN
            // Clamp the sample outside this word's animation window. Settled
            // words and those yet to start don't rebuild effects every frame.
            readonly property real duration: Logic.wordDuration(modelData, nextTime, root.lineEnd)
            readonly property real settle: modelData.time + Math.max(Logic.KARAOKE.glowMin, duration * Logic.KARAOKE.swipeRatio)
            readonly property real sample: {
                if (root.now < modelData.time)
                    return modelData.time - 1;
                if (root.now > root.lineEnd)
                    return Math.min(root.now, root.lineEnd + Logic.KARAOKE.fadeOut);
                return Math.min(root.animationTime, settle);
            }
            readonly property var look: Logic.wordLook(modelData, nextTime, root.line?.time, root.lineEnd, sample)
            readonly property var wobble: Logic.wordWobble(look.e)
            readonly property bool sweeping: look.lit > 0 && look.start < 1
            readonly property bool glowing: look.glow > 0.015

            width: dim.implicitWidth
            height: dim.implicitHeight
            x: box.x - (rtl ? width : 0) + (rtl ? -1 : 1) * wobble.tx * root.textSize
            y: box.y + (box.height - height) / 2 - 0.05 * root.textSize * look.hold
            scale: 1 + 0.04 * look.hold

            Text {
                id: dim
                text: word.modelData.text
                textFormat: Text.PlainText
                font: plain.font
                renderType: Text.CurveRendering
                color: root.ink
                opacity: 0.30
            }

            // One mask and glow per singing word. Drawing intact glyph runs
            // preserves kerning, ligatures and connected Arabic letters.
            Text {
                anchors.fill: parent
                text: dim.text
                textFormat: Text.PlainText
                font: dim.font
                renderType: Text.CurveRendering
                color: root.accent
                visible: word.look.lit > 0
                opacity: word.look.lit
                layer.enabled: word.sweeping || word.glowing
                layer.smooth: true
                layer.effect: MultiEffect {
                    maskEnabled: word.sweeping
                    maskSource: sweep
                    maskSpreadAtMin: 1
                    maskThresholdMin: 0.5
                    shadowEnabled: word.glowing
                    shadowColor: root.accent
                    shadowOpacity: 0.5
                    shadowBlur: word.look.glow
                    shadowHorizontalOffset: 0
                    shadowVerticalOffset: 0
                    blurMax: 12
                }
            }

            Rectangle {
                id: sweep
                readonly property var stops: Logic.sweepMask(word.look.start, word.look.end, word.rtl)
                anchors.fill: parent
                visible: false
                layer.enabled: word.sweeping
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, sweep.stops[1]) }
                    GradientStop { position: sweep.stops[2]; color: Qt.rgba(1, 1, 1, sweep.stops[3]) }
                    GradientStop { position: sweep.stops[4]; color: Qt.rgba(1, 1, 1, sweep.stops[5]) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, sweep.stops[7]) }
                }
            }
        }
    }
}
