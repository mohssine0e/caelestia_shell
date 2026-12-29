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
        implicitHeight: Math.max(46, content.implicitHeight + 18)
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
            anchors.margins: 6
            spacing: 6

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
                id: timeText
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: 78
                Layout.minimumWidth: 78
                Layout.maximumWidth: 78
                text: FocusTimer.formattedTime
                horizontalAlignment: Text.AlignHCenter
                font: Qt.font({ family: Tokens.font.mono.medium.family, pixelSize: 16, weight: Font.Medium })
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

        Canvas {
            anchors.fill: parent
            z: 2
            visible: FocusTimer.isRunning
            opacity: 0.8
            property real phase: 0
            onPhaseChanged: requestPaint()
            NumberAnimation on phase {
                from: 0
                to: 1
                duration: 3600
                loops: Animation.Infinite
                running: FocusTimer.isRunning && root.visible && !!root.windowRef?.visible
            }
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                const inset = 1.5
                const w = width - inset * 2
                const h = height - inset * 2
                const r = Math.min(10.5, w / 2, h / 2)
                const straightX = w - 2 * r
                const straightY = h - 2 * r
                const arc = Math.PI * r / 2
                const perimeter = 2 * (straightX + straightY) + 4 * arc
                if (perimeter <= 0) return
                function pointAt(distance) {
                    let d = ((distance % perimeter) + perimeter) % perimeter
                    if (d < straightX) return [inset + r + d, inset]
                    d -= straightX
                    if (d < arc) {
                        const a = -Math.PI / 2 + d / r
                        return [inset + w - r + r * Math.cos(a), inset + r + r * Math.sin(a)]
                    }
                    d -= arc
                    if (d < straightY) return [inset + w, inset + r + d]
                    d -= straightY
                    if (d < arc) {
                        const a = d / r
                        return [inset + w - r + r * Math.cos(a), inset + h - r + r * Math.sin(a)]
                    }
                    d -= arc
                    if (d < straightX) return [inset + w - r - d, inset + h]
                    d -= straightX
                    if (d < arc) {
                        const a = Math.PI / 2 + d / r
                        return [inset + r + r * Math.cos(a), inset + h - r + r * Math.sin(a)]
                    }
                    d -= arc
                    if (d < straightY) return [inset, inset + h - r - d]
                    d -= straightY
                    const a = Math.PI + d / r
                    return [inset + r + r * Math.cos(a), inset + r + r * Math.sin(a)]
                }
                const length = Math.min(58, perimeter / 5)
                const start = phase * perimeter
                const first = pointAt(start)
                ctx.beginPath()
                ctx.moveTo(first[0], first[1])
                for (let distance = 2; distance < length; distance += 2) {
                    const point = pointAt(start + distance)
                    ctx.lineTo(point[0], point[1])
                }
                const last = pointAt(start + length)
                ctx.lineTo(last[0], last[1])
                ctx.strokeStyle = ringContainer.activeColour
                ctx.lineWidth = 1.7
                ctx.lineCap = "round"
                ctx.stroke()
            }
        }
    }
}
