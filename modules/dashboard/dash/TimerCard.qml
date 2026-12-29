pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// Compact focus timer control card for the dashboard tab.
// Sits in the top row next to the user card, keeping the calendar full width.
StyledRect {
    id: root

    readonly property bool isBreak: ["break", "shortBreak", "longBreak"].includes(FocusTimer.mode)
    readonly property bool isStopwatch: FocusTimer.mode === "stopwatch"
    readonly property color accent: isBreak ? Colours.palette.m3tertiary
        : isStopwatch ? Colours.palette.m3secondary : Colours.palette.m3primary
    readonly property color accentText: isBreak ? Colours.palette.m3onTertiary
        : isStopwatch ? Colours.palette.m3onSecondary : Colours.palette.m3onPrimary
    readonly property string statusText: FocusTimer.taskPhaseString || (!FocusTimer.isRunning
        ? Tr.tr("Paused") : isStopwatch ? Tr.tr("Stopwatch") : isBreak ? Tr.tr("Break") : Tr.tr("Focus"))

    color: FocusTimer.isRunning ? Qt.tint(Colours.tPalette.surfaceContainer, Qt.alpha(accent, 0.055))
        : Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.extraLarge
    border.width: 1
    border.color: Qt.alpha(Colours.palette.outlineVariant, 0.7)

    implicitWidth: 300
    implicitHeight: 132

    component RoundControl: IconButton {
        isRound: true
        radiusMorph: false
        font: Tokens.font.icon.small
        scale: pressed ? 0.92 : 1

        Behavior on scale { Anim { type: Anim.FastSpatial } }
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 16
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            // ── Ring + time ──────────────────────────────────────
            Item {
                implicitWidth: 50
                implicitHeight: 50

                RectangularShadow {
                    anchors.fill: parent
                    radius: width / 2
                    blur: 12
                    color: root.accent
                    opacity: FocusTimer.isRunning ? 0.13 : 0

                    Behavior on opacity { Anim { type: Anim.DefaultEffects } }
                }

                CircularProgress {
                    anchors.fill: parent
                    strokeWidth: 3
                    spacing: 1
                    hasEndIndicator: false
                    value: FocusTimer.progress
                    fgColour: root.accent
                    bgColour: Qt.alpha(root.accent, 0.16)

                    // The stopwatch already sweeps continuously and wraps every minute.
                    Behavior on value {
                        enabled: !root.isStopwatch && FocusTimer.isRunning
                        Anim { type: Anim.DefaultEffects }
                    }
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.isStopwatch ? "timer" : root.isBreak ? "coffee" : "bolt"
                    fontStyle: Tokens.font.icon.small
                    color: root.accent
                    fill: 1
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1

                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: FocusTimer.formattedTime
                    font.family: Tokens.font.mono.medium.family
                    font.pixelSize: 26
                    font.weight: Font.DemiBold
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 12
                    color: FocusTimer.isRunning ? root.accent : Colours.palette.m3onSurface
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    StyledRect {
                        implicitWidth: 6
                        implicitHeight: 6
                        radius: 3
                        color: FocusTimer.isRunning ? root.accent : Colours.palette.m3outline
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.statusText
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                        elide: Text.ElideRight
                    }
                }
            }

            // ── Play / pause + reset ─────────────────────────────
            RoundControl {
                implicitWidth: 46
                implicitHeight: 46
                type: IconButton.Filled
                inactiveColour: root.accent
                inactiveOnColour: root.accentText
                icon: FocusTimer.isRunning ? "pause" : "play_arrow"
                label.animate: true
                onClicked: FocusTimer.toggle()
            }

            RoundControl {
                implicitWidth: 36
                implicitHeight: 36
                type: IconButton.Tonal
                inactiveColour: Qt.alpha(root.accent, 0.12)
                inactiveOnColour: root.accent
                icon: "replay"
                onClicked: FocusTimer.reset()
            }
        }

        // ── Mode Switcher + HUD toggle ───────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            StyledRect {
                id: modes

                readonly property var presets: [
                    { icon: "work", text: Tr.tr("Work"), value: "work", minutes: 35 },
                    { icon: "coffee", text: Tr.tr("Break"), value: "break", minutes: 5 },
                    { icon: "timer", text: Tr.tr("Stopwatch"), value: "stopwatch", minutes: 0 }
                ]
                readonly property int selected: presets.findIndex(p => p.value === (root.isBreak ? "break" : FocusTimer.mode))
                readonly property real slotWidth: selected < 0 ? (width - 6) / presets.length : 40
                readonly property real pillWidth: width - 6 - slotWidth * (presets.length - 1)

                Layout.fillWidth: true
                implicitHeight: 38
                radius: height / 2
                color: Qt.alpha(Colours.palette.m3onSurface, 0.06)

                StyledRect {
                    visible: modes.selected >= 0
                    x: 3 + modes.slotWidth * Math.max(0, modes.selected)
                    y: 3
                    width: modes.pillWidth
                    height: parent.height - 6
                    radius: height / 2
                    color: root.accent

                    Behavior on x { Anim { type: Anim.FastEffects } }
                }

                Row {
                    anchors.fill: parent
                    anchors.margins: 3

                    Repeater {
                        model: modes.presets

                        Item {
                            id: mode

                            required property var modelData
                            required property int index
                            readonly property bool selected: index === modes.selected
                            readonly property color foreground: selected ? root.accentText : Colours.palette.m3onSurfaceVariant

                            width: selected ? modes.pillWidth : modes.slotWidth
                            height: parent.height
                            clip: true

                            Behavior on width { Anim { type: Anim.FastEffects } }

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 6

                                MaterialIcon {
                                    text: mode.modelData.icon
                                    color: mode.foreground
                                    fill: mode.selected ? 1 : 0
                                    fontStyle: Tokens.font.icon.builders.small.scale(0.8).build()
                                }

                                StyledText {
                                    Layout.maximumWidth: Math.max(0, mode.width - 42)
                                    visible: mode.selected
                                    text: mode.modelData.text
                                    font: Tokens.font.label.small
                                    color: mode.foreground
                                    elide: Text.ElideRight
                                }
                            }

                            StateLayer {
                                radius: height / 2
                                color: mode.foreground
                                Accessible.name: mode.modelData.text
                                onClicked: {
                                    if (!mode.selected)
                                        FocusTimer.setPreset(mode.modelData.value, mode.modelData.minutes)
                                }
                            }
                        }
                    }
                }
            }

            StyledRect {
                implicitWidth: 1
                implicitHeight: 18
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)
            }

            RoundControl {
                implicitWidth: 34
                implicitHeight: 34
                type: IconButton.Text
                readonly property bool isHudOpen: ShellState.forActive()?.timer ?? false
                inactiveOnColour: isHudOpen ? root.accent : Qt.alpha(Colours.palette.m3onSurfaceVariant, hovered ? 1 : 0.7)
                icon: isHudOpen ? "visibility" : "visibility_off"
                onClicked: {
                    const st = ShellState.forActive()
                    if (st) st.timer = !st.timer
                }
            }
        }
    }
}
