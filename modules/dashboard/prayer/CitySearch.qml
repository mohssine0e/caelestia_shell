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

    Component.onCompleted: field.forceActiveFocus()
}
