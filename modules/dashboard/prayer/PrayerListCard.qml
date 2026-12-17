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

    signal settingsRequested

    property bool menuOpen: false

    StyledRect {
        id: card

        anchors.fill: parent

        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.largeIncreased
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.largeIncreased
            spacing: 2

            Repeater {
                model: PrayerTimes.rows

                delegate: PrayerRow {
                    required property var modelData
                    Layout.fillWidth: true
                    row: modelData
                }
            }

            Item {
                Layout.fillHeight: true
            }

            StyledRect {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.small
                Layout.bottomMargin: Tokens.spacing.small
                implicitHeight: 1
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                Item {
                    Layout.fillWidth: true
                }

                CircularIndicator {
                    visible: PrayerTimes.locating
                    running: visible
                    implicitSize: 20
                }

                IconTextButton {
                    id: locateButton
                    type: IconTextButton.Tonal
                    icon: "my_location"
                    text: Tr.tr("Use my location")
                    font: Tokens.font.label.medium
                    disabled: PrayerTimes.locating
                    onClicked: PrayerTimes.useMyLocation()
                }

                IconButton {
                    id: bellButton
                    type: IconButton.Tonal
                    icon: !PrayerTimes.notificationsEnabled || PrayerTimes.nextMuted
                        ? "notifications_off"
                        : "notifications_active"
                    onClicked: root.menuOpen = !root.menuOpen
                }

                IconButton {
                    id: gearButton
                    type: IconButton.Tonal
                    icon: "settings"
                    onClicked: root.settingsRequested()
                }
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        visible: root.menuOpen
        z: 10
        onClicked: root.menuOpen = false
    }

    StyledRect {
        id: bellMenu

        visible: root.menuOpen
        z: 20

        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: Tokens.padding.largeIncreased
        anchors.bottomMargin: 58

        implicitWidth: 230

        color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 1)
        radius: Tokens.rounding.medium
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.spacing.extraSmall
            spacing: 0

            MenuAction {
                text: PrayerTimes.notificationsEnabled ? Tr.tr("Turn reminders off") : Tr.tr("Turn reminders on")
                onClicked: {
                    PrayerTimes.toggleNotifications();
                    root.menuOpen = false;
                }
            }

            MenuAction {
                visible: PrayerTimes.nextKey.length > 0
                text: PrayerTimes.nextMuted ? Tr.tr("Unmute next prayer") : Tr.tr("Mute next prayer")
                onClicked: {
                    if (PrayerTimes.nextMuted)
                        PrayerTimes.unmuteNextPrayer();
                    else
                        PrayerTimes.muteNextPrayer();
                    root.menuOpen = false;
                }
            }

            MenuAction {
                text: PrayerTimes.notificationsEnabled ? Tr.tr("Mute all") : Tr.tr("Unmute all")
                onClicked: {
                    if (PrayerTimes.notificationsEnabled)
                        PrayerTimes.muteAll();
                    else
                        PrayerTimes.unmuteAll();
                    root.menuOpen = false;
                }
            }
        }
    }

    component MenuAction: Item {
        id: action

        property alias text: label.text
        signal clicked

        Layout.fillWidth: true
        implicitHeight: 34

        Rectangle {
            anchors.fill: parent
            radius: Tokens.rounding.small
            color: Colours.palette.m3onSurface
            opacity: area.pressed ? 0.12 : area.containsMouse ? 0.06 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }
        }

        StyledText {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Tokens.padding.small
            anchors.rightMargin: Tokens.padding.small
            font: Tokens.font.body.small
            elide: Text.ElideRight
        }

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            onClicked: action.clicked()
        }
    }
}
