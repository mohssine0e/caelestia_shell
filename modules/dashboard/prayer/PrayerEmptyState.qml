import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

StyledRect {
    id: root

    property string icon: "location_on"
    property string title: ""
    property string message: ""
    property string primaryText: ""
    property string primaryIcon: "refresh"
    property string secondaryText: ""
    property string secondaryIcon: "settings"
    property bool busy: false

    signal primaryClicked
    signal secondaryClicked

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.largeIncreased
    border.width: 1
    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

    ColumnLayout {
        anchors.centerIn: parent
        spacing: Tokens.spacing.medium

        MaterialIcon {
            Layout.alignment: Qt.AlignHCenter
            text: root.icon
            color: Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.builders.extraLarge.weight(Font.DemiBold).build()
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: root.title
            font: Tokens.font.title.medium
            color: Colours.palette.m3onSurface
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: 420
            text: root.message
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.spacing.small
            spacing: Tokens.spacing.small

            IconTextButton {
                visible: root.primaryText.length > 0
                type: IconTextButton.Tonal
                icon: root.busy ? "" : root.primaryIcon
                text: root.primaryText
                font: Tokens.font.label.medium
                onClicked: root.primaryClicked()
            }

            IconTextButton {
                visible: root.secondaryText.length > 0
                type: IconTextButton.Text
                icon: root.secondaryIcon
                text: root.secondaryText
                font: Tokens.font.label.medium
                onClicked: root.secondaryClicked()
            }

            CircularIndicator {
                visible: root.busy
                running: visible
                implicitSize: 22
            }
        }
    }
}
