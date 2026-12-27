pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

Rectangle {
    id: root

    required property var commands
    property string title: ""
    property string description: ""
    property real zoomLevel: 1.0
    function zoomPx(base): int { return Math.round(base * root.zoomLevel); }

    implicitHeight: content.implicitHeight + 16
    radius: Tokens.rounding.small
    color: Colours.palette.m3surfaceContainerLow
    border.width: 1
    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 8
        spacing: 3

        StyledText {
            Layout.fillWidth: true
            visible: root.title.length > 0
            text: root.title
            font: Qt.font({ family: Tokens.font.label.small.family, pixelSize: root.zoomPx(12),
                weight: Tokens.font.label.small.weight })
            color: Colours.palette.m3onSurface
        }
        StyledText {
            Layout.fillWidth: true
            visible: root.description.length > 0
            text: root.description
            font: Qt.font({ family: Tokens.font.body.small.family, pixelSize: root.zoomPx(13),
                weight: Tokens.font.body.small.weight })
            color: Colours.palette.m3onSurfaceVariant
            wrapMode: Text.Wrap
        }
        Repeater {
            model: root.commands
            delegate: Item {
                id: commandRow
                required property var modelData
                required property int index
                property bool copied: false
                readonly property bool wideCommand: commandText.implicitWidth > Math.min(420, width * 0.52)
                Layout.fillWidth: true
                implicitHeight: row.implicitHeight + (index > 0 ? 8 : 0)

                Rectangle {
                    visible: commandRow.index > 0
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: Qt.alpha(Colours.palette.m3outlineVariant, 0.35)
                }
                GridLayout {
                    id: row
                    anchors.top: parent.top
                    anchors.topMargin: commandRow.index > 0 ? 8 : 0
                    anchors.left: parent.left
                    anchors.right: parent.right
                    columns: commandRow.wideCommand ? 2 : 3
                    columnSpacing: 8
                    rowSpacing: 2

                    Flickable {
                        Layout.row: 0
                        Layout.column: 0
                        Layout.fillWidth: commandRow.wideCommand
                        Layout.preferredWidth: commandRow.wideCommand ? -1 : Math.min(420, row.width * 0.52)
                        implicitHeight: commandText.implicitHeight
                        contentWidth: Math.max(width, commandText.implicitWidth)
                        contentHeight: height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        StyledText {
                            id: commandText
                            text: commandRow.modelData.cmd || ""
                            font: Qt.font({
                                family: Tokens.font.mono.small.family,
                                pixelSize: root.zoomPx(13),
                                weight: Font.Normal
                            })
                            color: Colours.palette.m3primary
                            wrapMode: Text.NoWrap
                        }
                    }
                    StyledText {
                        Layout.row: commandRow.wideCommand ? 1 : 0
                        Layout.column: commandRow.wideCommand ? 0 : 1
                        Layout.columnSpan: commandRow.wideCommand ? 2 : 1
                        Layout.fillWidth: true
                        visible: !!text
                        text: commandRow.modelData.desc || ""
                        font: Qt.font({ family: Tokens.font.body.small.family, pixelSize: root.zoomPx(13),
                            weight: Tokens.font.body.small.weight })
                        color: Colours.palette.m3onSurfaceVariant
                        wrapMode: Text.Wrap
                    }
                    Item {
                        Layout.row: 0
                        Layout.column: commandRow.wideCommand ? 1 : 2
                        implicitWidth: 20
                        implicitHeight: 20
                        MaterialIcon {
                            anchors.centerIn: parent
                            text: commandRow.copied ? "check" : "content_copy"
                            color: Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.size(root.zoomPx(12)).build()
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Quickshell.clipboardText = commandRow.modelData.cmd || ""
                                commandRow.copied = true
                                copyTimer.restart()
                            }
                        }
                    }
                }
                Timer {
                    id: copyTimer
                    interval: 1500
                    onTriggered: commandRow.copied = false
                }
            }
        }
    }
}
