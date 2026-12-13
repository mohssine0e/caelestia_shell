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

    property bool showVisualizer: true

    implicitWidth: Tokens.sizes.dashboard.mediaSectionWidth
    implicitHeight: mainCol.implicitHeight + Tokens.padding.medium * 2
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
            anchors.margins: Tokens.padding.medium
            spacing: Tokens.spacing.small

            // Row 1: "Lyrics Sync" + Player Selector (Brave) + More button
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                spacing: Tokens.spacing.smaller

                MaterialIcon {
                    text: "lyrics"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.builders.small.build()
                }

                StyledText {
                    text: Tr.tr("Lyrics Sync")
                    font: Tokens.font.label.medium
                    color: Colours.palette.m3onSurface
                }

                Item {
                    Layout.fillWidth: true
                }

                SplitButton {
                    type: SplitButton.Tonal
                    disabled: !Players.list.length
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

                        model: Players.list

                        PlayerItem {}
                    }
                }
            }

            // Divider
            // Rectangle {
            //     Layout.fillWidth: true
            //     height: 1
            //     color: Qt.alpha(Colours.palette.m3outlineVariant, 0.25)
            // }

            // Row 2: Equal-width Split Toggle Pills (Visualizer | Lyrics)
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                spacing: Tokens.spacing.smaller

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

                            checked: root.showVisualizer
                            onToggled: root.showVisualizer = checked
                        }
                    }
                }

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
                    enabled: LyricsSource.offset !== 0
                    onClicked: LyricsSource.resetOffset()
                }
            }

            // Centered Offset Readout Pill (0 ms)
            StyledRect {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: badgeText.implicitWidth + Tokens.padding.medium * 2
                implicitHeight: 24
                radius: Tokens.rounding.small
                color: LyricsSource.offset !== 0 ? Qt.alpha(Colours.palette.m3primary, 0.15) : Colours.tPalette.m3surfaceContainerHigh
                border.width: 1
                border.color: LyricsSource.offset !== 0 ? Qt.alpha(Colours.palette.m3primary, 0.4) : Qt.alpha(Colours.palette.m3outlineVariant, 0.4)

                StyledText {
                    id: badgeText

                    anchors.centerIn: parent
                    text: {
                        const ms = Math.round(LyricsSource.offset * 1000);
                        return (ms > 0 ? "+" : "") + ms + " ms";
                    }
                    font: Tokens.font.label.small
                    color: LyricsSource.offset !== 0 ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                }
            }

            // Row 4: Interactive Offset Slider Line [- ———•——— +]
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                spacing: Tokens.spacing.smaller

                IconButton {
                    type: IconButton.Tonal
                    icon: "remove"
                    implicitWidth: 26
                    implicitHeight: 26
                    onClicked: LyricsSource.nudgeOffset(-0.05)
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
                        color: Colours.palette.m3primary
                    }

                    Rectangle {
                        id: handle

                        width: 12
                        height: 12
                        radius: 6
                        color: Colours.palette.m3primary
                        anchors.verticalCenter: parent.verticalCenter

                        x: {
                            const clamped = Math.max(-1.0, Math.min(1.0, LyricsSource.offset));
                            const norm = (clamped + 1.0) / 2.0;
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

                        function applyFromX(posX) {
                            const norm = Math.max(0.0, Math.min(1.0, posX / sliderTrack.width));
                            const rawSeconds = norm * 2.0 - 1.0;
                            const snappedSeconds = Math.round(rawSeconds / 0.05) * 0.05;
                            LyricsSource.nudgeOffset(snappedSeconds - LyricsSource.offset);
                        }

                        onPressed: mouse => applyFromX(mouse.x)
                        onPositionChanged: mouse => {
                            if (pressed)
                                applyFromX(mouse.x);
                        }
                    }
                }

                IconButton {
                    type: IconButton.Tonal
                    icon: "add"
                    implicitWidth: 26
                    implicitHeight: 26
                    onClicked: LyricsSource.nudgeOffset(0.05)
                }
            }

            // Benchmark Labels Below Track (-50 ms ... 0 ms ... +50 ms)
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: mainCol.width
                Layout.leftMargin: 32
                Layout.rightMargin: 32

                StyledText {
                    text: "-50 ms"
                    font: Tokens.font.label.small
                    color: Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.6)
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
                    text: "0 ms"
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
                    text: "+50 ms"
                    font: Tokens.font.label.small
                    color: Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.6)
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