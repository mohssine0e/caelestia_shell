pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services

FocusScope {
    id: root

    property var windowRef: null
    signal dismissRequested()

    readonly property int ringSize: 26
    readonly property real ringStroke: 2.5

    implicitWidth: Math.max(232, content.implicitWidth + 16)
    implicitHeight: card.implicitHeight
    focus: true
    activeFocusOnTab: true

    readonly property var presetOrder: [
        { icon: "work", text: "", alwaysShowIcon: true, value: "work", minutes: 35 },
        { icon: "coffee", text: "", alwaysShowIcon: true, value: "shortBreak", minutes: 5 },
        { icon: "timer", text: "", alwaysShowIcon: true, value: "stopwatch", minutes: 0 }
    ]

    function cyclePreset(step): void {
        const current = (FocusTimer.mode === "break" || FocusTimer.mode === "longBreak")
            ? "shortBreak" : FocusTimer.mode
        const index = root.presetOrder.findIndex(p => p.value === current)
        const next = (Math.max(index, 0) + step + root.presetOrder.length) % root.presetOrder.length
        const preset = root.presetOrder[next]
        FocusTimer.setPreset(preset.value, preset.minutes)
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            FocusTimer.toggle()
            event.accepted = true
        } else if (event.key === Qt.Key_Q) {
            root.cyclePreset(event.modifiers & Qt.ShiftModifier ? -1 : 1)
            event.accepted = true
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            FocusTimer.adjustMinutes(event.key === Qt.Key_Up ? 1 : -1)
            event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
            root.dismissRequested()
            event.accepted = true
        }
    }

    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 3
    }

    StyledRect {
        id: card
        width: parent.width
        implicitHeight: Math.max(46, content.implicitHeight + 16)
        height: implicitHeight
        radius: 12
        color: Colours.tPalette.m3surfaceContainer
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.4)

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.ArrowCursor
            onPressed: {
                if (root.windowRef)
                    root.windowRef.startSystemMove()
            }
        }

        RowLayout {
            id: content
            anchors.fill: parent
            anchors.margins: 8
            spacing: 8

            Item {
                id: ringContainer
                implicitWidth: root.ringSize
                implicitHeight: root.ringSize
                Layout.alignment: Qt.AlignVCenter

                readonly property real ringRadius: (Math.min(width, height) - root.ringStroke) / 2
                readonly property real progress: Math.max(0, Math.min(1, FocusTimer.progress))
                readonly property color activeColour: (FocusTimer.mode === "break" || FocusTimer.mode === "shortBreak")
                    ? Colours.palette.m3tertiary
                    : (FocusTimer.mode === "stopwatch" ? Colours.palette.m3secondary : Colours.palette.m3primary)
                readonly property color trackColour: Qt.alpha(Colours.palette.m3outlineVariant, 0.4)

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    asynchronous: true

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: ringContainer.trackColour
                        strokeWidth: root.ringStroke
                        capStyle: ShapePath.RoundCap

                        PathAngleArc {
                            radiusX: ringContainer.ringRadius
                            radiusY: ringContainer.ringRadius
                            centerX: ringContainer.width / 2
                            centerY: ringContainer.height / 2
                            startAngle: -90
                            sweepAngle: 360
                        }
                    }

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: ringContainer.activeColour
                        strokeWidth: root.ringStroke
                        capStyle: ShapePath.RoundCap

                        PathAngleArc {
                            radiusX: ringContainer.ringRadius
                            radiusY: ringContainer.ringRadius
                            centerX: ringContainer.width / 2
                            centerY: ringContainer.height / 2
                            startAngle: -90
                            sweepAngle: 360 * ringContainer.progress
                        }
                    }
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    text: (FocusTimer.mode === "break" || FocusTimer.mode === "shortBreak")
                        ? "coffee"
                        : (FocusTimer.mode === "stopwatch" ? "timer" : "work")
                    fontStyle: Tokens.font.icon.builders.small.scale(0.65).build()
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                text: FocusTimer.formattedTime
                font: Tokens.font.title.small
                color: Colours.palette.m3onSurface
            }

            Item { Layout.fillWidth: true }

            BtnSwitcher {
                Layout.alignment: Qt.AlignVCenter
                givenHeight: 30
                font: Tokens.font.label.small
                borderColor: Qt.alpha(Colours.palette.m3outlineVariant, 0.55)
                model: root.presetOrder
                currentValue: (FocusTimer.mode === "break" || FocusTimer.mode === "shortBreak" || FocusTimer.mode === "longBreak")
                    ? "shortBreak" : FocusTimer.mode

                onActivated: value => {
                    const preset = model.find(p => p.value === value)
                    if (preset)
                        FocusTimer.setPreset(preset.value, preset.minutes)
                }
            }
        }
    }
}
