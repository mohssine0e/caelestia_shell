import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.modules.nexus.common
import qs.services

Item {
    id: root

    required property ScreenState screenState

    readonly property real maxOffset: 5.0
    readonly property real coarseStep: 2.0
    readonly property bool isUnderflow: LyricsSource.offset <= -root.maxOffset + 0.001
    readonly property bool isPositiveOverflow: LyricsSource.offset >= root.maxOffset - 0.001
    readonly property bool isOverflow: Math.abs(LyricsSource.offset) > root.maxOffset + 0.001
    readonly property color accentColor: root.isOverflow ? Colours.palette.m3tertiary : Colours.palette.m3primary

    implicitWidth: Tokens.sizes.dashboard.mediaSectionWidth
    implicitHeight: mainCol.implicitHeight + Tokens.padding.small * 2
    Layout.fillHeight: true

    StyledRect {
        anchors.fill: parent
        radius: Tokens.rounding.medium
        color: Qt.alpha(Colours.tPalette.m3surfaceContainer, 0.75)
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.4)
        clip: true

        ColumnLayout {
            id: mainCol

            anchors.fill: parent
            anchors.margins: Tokens.padding.small
            spacing: Tokens.spacing.small

            // Row 1: "Media From" + Player Selector
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: "lyrics"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.builders.small.build()
                }

                StyledText {
                    text: Tr.tr("Media From")
                    font: Tokens.font.label.medium
                    color: Colours.palette.m3onSurface
                }

                Item {
                    Layout.fillWidth: true
                }

                SplitButton {
                    type: SplitButton.Tonal
                    disabled: !Players.selectable.length
                    active: menuItems.find(m => m.modelData === Players.active) ?? menuItems[0] ?? null
                    menu.onItemSelected: item => Players.manualActive = (item as PlayerItem).modelData

                    menuItems: playerList.instances
                    fallbackIcon: "music_off"
                    fallbackText: Players.active ? Players.getIdentity(Players.active) : Tr.trCtx("No players", "no media players active")

                    minLeftWidth: 36
                    label.Layout.maximumWidth: 54
                    label.elide: Text.ElideRight

                    stateLayer.disabled: true
                    menuOnTop: false

                    Variants {
                        id: playerList

                        model: Players.selectable

                        PlayerItem {}
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                visible: text.length > 0
                text: LyricsSource.unisonCredit || LyricsSource.sourceLabel
                textFormat: LyricsSource.unisonCredit ? Text.StyledText : Text.PlainText
                font: Tokens.font.label.small
                color: Colours.palette.m3onSurfaceVariant
                linkColor: Colours.palette.m3primary
                elide: Text.ElideRight
                onLinkActivated: link => Qt.openUrlExternally(link)
            }

            // Divider
            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.25)
            }

            // Row 2: Equal-width Split Toggle Pills (Lyrics | Visuals)
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                spacing: Tokens.spacing.small

                // Card 1: Show Lyrics
                StyledRect {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 0
                    implicitHeight: 46
                    radius: Tokens.rounding.medium
                    color: Qt.alpha(Colours.tPalette.m3surfaceContainerHigh, 0.65)
                    border.width: 1
                    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.4)
                    clip: true

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            text: Tr.tr("Lyrics")
                            font: Tokens.font.label.small
                            color: Colours.palette.m3onSurface
                            lineHeight: 1.1
                            elide: Text.ElideRight
                        }

                        StyledSwitch {
                            id: lyricsSwitch

                            checked: root.screenState.lyricsOverlayEnabled
                            onToggled: root.screenState.lyricsOverlayEnabled = checked
                        }
                    }
                }

                // Card 2: Show Visualizer
                StyledRect {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 0
                    implicitHeight: 46
                    radius: Tokens.rounding.medium
                    color: Qt.alpha(Colours.tPalette.m3surfaceContainerHigh, 0.65)
                    border.width: 1
                    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.4)
                    clip: true

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            text: Tr.tr("Visuals")
                            font: Tokens.font.label.small
                            color: Colours.palette.m3onSurface
                            lineHeight: 1.1
                            elide: Text.ElideRight
                        }

                        StyledSwitch {
                            id: visSwitch

                            checked: root.screenState.musicVisualizerEnabled ?? true
                            onToggled: root.screenState.musicVisualizerEnabled = checked
                        }
                    }
                }
            }

            // Divider
            Rectangle {
                Layout.fillWidth: true
                height: 1
                visible: LyricsSource.status === "synced" || LyricsSource.status === "plain"
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.25)
            }

            // Row 2.5: AI lyrics translation toggle (Arabic only)
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                visible: LyricsSource.status === "synced" || LyricsSource.status === "plain"
                spacing: Tokens.spacing.extraSmall

                MaterialIcon {
                    text: "translate"
                    color: LyricsSource.translating ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.builders.small.build()
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Translate to Arabic")
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                    elide: Text.ElideRight
                }

                Item {
                    implicitWidth: translationSwitch.implicitWidth
                    implicitHeight: translationSwitch.implicitHeight

                    StyledSwitch {
                        id: translationSwitch
                        anchors.centerIn: parent
                        visible: !LyricsSource.translating
                        checked: LyricsSource.translationActive
                        onClicked: LyricsSource.toggleTranslation()
                    }

                    CircularIndicator {
                        anchors.centerIn: parent
                        visible: LyricsSource.translating
                        running: visible
                        implicitSize: 22
                    }

                    Connections {
                        target: LyricsSource
                        function onTranslationActiveChanged() {
                            translationSwitch.checked = LyricsSource.translationActive;
                        }
                        function onTranslatingChanged() {
                            if (!LyricsSource.translating)
                                translationSwitch.checked = LyricsSource.translationActive;
                        }
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                visible: LyricsSource.translationError.length > 0
                text: LyricsSource.translationError
                color: Colours.palette.m3error
                font: Tokens.font.label.small
                wrapMode: Text.WordWrap
            }

            // Divider
            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.25)
            }

            // Row 3: "Lyrics Offset" + Reset icon on right
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width

                StyledText {
                    text: Tr.tr("Lyrics Offset")
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                }

                Item {
                    Layout.fillWidth: true
                }

                IconButton {
                    type: IconButton.Text
                    icon: "restart_alt"
                    implicitWidth: 26
                    implicitHeight: 26
                    enabled: Math.round(LyricsSource.offset * 1000) !== 0
                    onClicked: LyricsSource.resetOffset()
                }
            }

            // Centered Offset Readout Pill (unbounded ms value; highlights in tertiary color past ±5s)
            StyledRect {
                readonly property int offsetMs: Math.round(LyricsSource.offset * 1000)

                Layout.alignment: Qt.AlignHCenter
                implicitWidth: badgeText.implicitWidth + Tokens.padding.medium * 2
                implicitHeight: 24
                radius: Tokens.rounding.small
                color: offsetMs !== 0 ? Qt.alpha(root.accentColor, 0.15) : Colours.tPalette.m3surfaceContainerHigh
                border.width: 1
                border.color: offsetMs !== 0 ? Qt.alpha(root.accentColor, 0.45) : Qt.alpha(Colours.palette.m3outlineVariant, 0.4)

                StyledText {
                    id: badgeText

                    anchors.centerIn: parent
                    text: (parent.offsetMs > 0 ? "+" : "") + parent.offsetMs + " ms"
                    font: Tokens.font.label.small
                    color: parent.offsetMs !== 0 ? root.accentColor : Colours.palette.m3onSurfaceVariant
                }
            }

            // Row 4: Interactive Offset Slider Line ([<<] - ———•——— + [>>])
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                spacing: 4

                // Coarse -2s button (appears at or past -5s)
                IconButton {
                    type: IconButton.Filled
                    icon: "keyboard_double_arrow_left"
                    implicitWidth: 24
                    implicitHeight: 26
                    visible: root.isUnderflow || root.isPositiveOverflow
                    onClicked: {
                        const target = Math.round((LyricsSource.offset - root.coarseStep) * 20) / 20;
                        LyricsSource.nudgeOffset(target - LyricsSource.offset);
                    }
                }

                // Fine -50ms button
                IconButton {
                    type: root.isUnderflow ? IconButton.Filled : IconButton.Tonal
                    icon: "remove"
                    implicitWidth: 24
                    implicitHeight: 26
                    onClicked: {
                        const target = Math.round((LyricsSource.offset - 0.05) * 20) / 20;
                        LyricsSource.nudgeOffset(target - LyricsSource.offset);
                    }
                }

                Item {
                    id: sliderTrack

                    Layout.fillWidth: true
                    implicitHeight: 24

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 3
                        radius: 1.5
                        color: Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.25)
                    }

                    Row {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Math.max(0, (parent.width - 5 * 2) / 4)

                        Repeater {
                            model: 5

                            Rectangle {
                                width: 2
                                height: index === 2 ? 10 : 5
                                radius: 1
                                color: Qt.alpha(Colours.palette.m3onSurfaceVariant, index === 2 ? 0.65 : 0.3)
                            }
                        }
                    }

                    Rectangle {
                        readonly property real centerPos: parent.width / 2
                        readonly property real handlePos: handle.x + handle.width / 2

                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.min(centerPos, handlePos)
                        width: Math.abs(centerPos - handlePos)
                        height: 3
                        radius: 1.5
                        color: root.accentColor
                    }

                    Rectangle {
                        id: handle

                        width: 12
                        height: 12
                        radius: 6
                        color: root.accentColor
                        anchors.verticalCenter: parent.verticalCenter

                        x: {
                            const clamped = Math.max(-root.maxOffset, Math.min(root.maxOffset, LyricsSource.offset));
                            const norm = (clamped + root.maxOffset) / (2.0 * root.maxOffset);
                            return norm * (sliderTrack.width - width);
                        }

                        Behavior on x {
                            enabled: !trackMouseArea.pressed
                            NumberAnimation {
                                duration: 120
                                easing.type: Easing.OutQuad
                            }
                        }
                    }

                    MouseArea {
                        id: trackMouseArea

                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor

                        function applyFromX(posX): void {
                            const usable = Math.max(1, sliderTrack.width - handle.width);
                            const norm = Math.max(0.0, Math.min(1.0, (posX - handle.width / 2) / usable));
                            const rawSeconds = norm * (2.0 * root.maxOffset) - root.maxOffset;
                            const snappedSeconds = Math.round(rawSeconds * 20) / 20;
                            const delta = snappedSeconds - LyricsSource.offset;
                            if (Math.abs(delta) >= 0.001)
                                LyricsSource.nudgeOffset(delta);
                        }

                        onPressed: mouse => applyFromX(mouse.x)
                        onPositionChanged: mouse => {
                            if (pressed)
                                applyFromX(mouse.x);
                        }
                    }
                }

                // Fine +50ms button
                IconButton {
                    type: root.isPositiveOverflow ? IconButton.Filled : IconButton.Tonal
                    icon: "add"
                    implicitWidth: 24
                    implicitHeight: 26
                    onClicked: {
                        const target = Math.round((LyricsSource.offset + 0.05) * 20) / 20;
                        LyricsSource.nudgeOffset(target - LyricsSource.offset);
                    }
                }

                // Coarse +2s button (appears at or past +5s)
                IconButton {
                    type: IconButton.Filled
                    icon: "keyboard_double_arrow_right"
                    implicitWidth: 24
                    implicitHeight: 26
                    visible: root.isPositiveOverflow || root.isUnderflow
                    onClicked: {
                        const target = Math.round((LyricsSource.offset + root.coarseStep) * 20) / 20;
                        LyricsSource.nudgeOffset(target - LyricsSource.offset);
                    }
                }
            }

            // Benchmark Labels Below Track (-5s ... 0 ... +5s)
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                Layout.leftMargin: root.isUnderflow ? 56 : 28
                Layout.rightMargin: root.isPositiveOverflow ? 56 : 28

                StyledText {
                    text: "-" + root.maxOffset + "s"
                    font: Tokens.font.label.small
                    color: root.isUnderflow ? root.accentColor : Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.6)
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledText {
                    text: "•••"
                    font: Tokens.font.label.small
                    color: Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.35)
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledText {
                    text: "0"
                    font: Tokens.font.label.small
                    color: Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.7)
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledText {
                    text: "•••"
                    font: Tokens.font.label.small
                    color: Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.35)
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledText {
                    text: "+" + root.maxOffset + "s"
                    font: Tokens.font.label.small
                    color: root.isPositiveOverflow ? root.accentColor : Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.6)
                }
            }
        }
    }

    component PlayerItem: MenuItem {
        required property MprisPlayer modelData

        icon: modelData === Players.active ? "check" : ""
        text: Players.getIdentity(modelData)
        activeIcon: "animated_images"
    }
}
