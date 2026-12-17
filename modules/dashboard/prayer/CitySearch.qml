pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    property alias text: field.text
    property var results: []
    property string selectedName: ""
    property int maxRows: 3

    readonly property int visibleResults: Math.min(results.length, maxRows)

    signal queryEdited(string query)
    signal accepted(string query)
    signal cancelled
    signal selected(string name)

    implicitHeight: 40

    StyledTextField {
        id: field

        anchors.fill: parent

        placeholderText: Tr.tr("Search city...")
        placeholderFloats: false
        horizontalPadding: 10
        verticalPadding: 6
        rightPadding: closeButton.width + Tokens.spacing.extraSmall
        borderWidth: 1
        radius: Tokens.rounding.small
        font: Tokens.font.body.small
        clip: true
        onTextEdited: root.queryEdited(text)
        onAccepted: root.accepted(text)
        Keys.onEscapePressed: root.cancelled()
    }

    IconButton {
        id: closeButton
        anchors.right: parent.right
        anchors.rightMargin: Tokens.padding.extraSmall
        anchors.verticalCenter: parent.verticalCenter
        type: IconButton.Text
        icon: "close"
        padding: Tokens.padding.extraSmall
        onClicked: root.cancelled()
    }

    StyledRect {
        id: resultsMenu

        readonly property color menuColor: Colours.layer(Colours.palette.m3surfaceContainerHigh, 1)
        readonly property color menuBorder: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

        visible: root.visibleResults > 0
        z: 20

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.top
        anchors.bottomMargin: 5
        width: parent.width
        implicitHeight: root.visibleResults * 32 + Tokens.spacing.extraSmall * 2

        color: menuColor
        radius: Tokens.rounding.medium
        border.width: 1
        border.color: menuBorder

        CityResultsList {
            anchors.fill: parent
            anchors.margins: Tokens.spacing.extraSmall
            results: root.results
            selectedName: root.selectedName
            maxRows: root.maxRows
            onSelected: name => root.selected(name)
        }

        Shape {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -5
            width: 12
            height: 6

            ShapePath {
                strokeColor: resultsMenu.menuBorder
                strokeWidth: 1
                fillColor: resultsMenu.menuColor
                startX: 0
                startY: 0
                PathLine { x: 6; y: 6 }
                PathLine { x: 12; y: 0 }
                PathLine { x: 0; y: 0 }
            }
        }
    }

    Component.onCompleted: field.forceActiveFocus()
}
