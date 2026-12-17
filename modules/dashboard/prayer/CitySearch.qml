pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls

Item {
    id: root

    property alias text: field.text

    signal queryEdited(string query)
    signal accepted(string query)
    signal cancelled

    implicitHeight: 34

    StyledTextField {
        id: field

        anchors.left: parent.left
        anchors.right: closeButton.left
        anchors.rightMargin: Tokens.spacing.extraSmall
        anchors.verticalCenter: parent.verticalCenter

        placeholderText: Tr.tr("Search city...")
        placeholderFloats: false
        horizontalPadding: 10
        verticalPadding: 5
        borderWidth: 1
        radius: Tokens.rounding.small
        font: Tokens.font.body.small
        onTextEdited: root.queryEdited(text)
        onAccepted: root.accepted(text)
        Keys.onEscapePressed: root.cancelled()
    }

    IconButton {
        id: closeButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        type: IconButton.Text
        icon: "close"
        onClicked: root.cancelled()
    }

    Component.onCompleted: field.forceActiveFocus()
}
