pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    property var results: []
    property string selectedName: ""
    property int maxRows: 6

    signal selected(string name)

    implicitHeight: Math.min(results.length, maxRows) * 32

    ListView {
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        spacing: 0
        model: root.results

        delegate: Item {
            id: cityRow

            required property var modelData

            readonly property bool selected: root.selectedName === cityRow.modelData.name

            width: ListView.view.width
            height: 32

            Rectangle {
                anchors.fill: parent
                radius: Tokens.rounding.small
                color: Colours.palette.m3onSurface
                opacity: cityMouse.pressed ? 0.12 : cityMouse.containsMouse ? 0.06 : 0

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.small
                anchors.rightMargin: Tokens.padding.small
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: cityRow.modelData.name
                    font: cityRow.selected
                        ? Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                        : Tokens.font.body.small
                    color: cityRow.selected ? Colours.palette.m3primary : Colours.palette.m3onSurface
                    elide: Text.ElideRight
                }

                MaterialIcon {
                    visible: cityRow.selected
                    text: "check"
                    color: Colours.palette.m3primary
                    fontStyle: Tokens.font.icon.builders.small.weight(Font.DemiBold).build()
                }
            }

            MouseArea {
                id: cityMouse
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.selected(cityRow.modelData.name)
            }
        }
    }
}
