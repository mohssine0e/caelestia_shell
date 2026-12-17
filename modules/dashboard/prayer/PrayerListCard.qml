pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import "../../../utils/scripts/prayer.js" as Logic

Item {
    id: root

    signal settingsRequested

    property bool menuOpen: false
    property bool searchOpen: false
    property string query: ""

    readonly property var cityResults: Logic.searchCities(query)
    readonly property int visibleResults: Math.min(cityResults.length, 3)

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

                IconTextButton {
                    visible: !root.searchOpen
                    type: IconTextButton.Tonal
                    icon: "location_on"
                    text: PrayerTimes.locationLabel
                    font: Tokens.font.label.medium
                    onClicked: {
                        root.query = "";
                        root.searchOpen = true;
                    }
                }

                CitySearch {
                    id: citySearch
                    visible: root.searchOpen
                    Layout.fillWidth: true
                    onQueryEdited: q => root.query = q
                    onAccepted: q => {
                        const matches = Logic.searchCities(q);
                        if (matches.length > 0) {
                            PrayerTimes.setCity(matches[0].name);
                            root.searchOpen = false;
                            root.query = "";
                        }
                    }
                    onCancelled: {
                        root.searchOpen = false;
                        root.query = "";
                    }
                }

                Item {
                    visible: !root.searchOpen
                    Layout.fillWidth: true
                }

                IconButton {
                    id: bellButton
                    type: IconButton.Tonal
                    icon: "notifications"
                    onClicked: root.menuOpen = !root.menuOpen
                }
            }
        }
    }

    StyledRect {
        id: cityMenu

        readonly property point inputPos: citySearch.mapToItem(root, 0, 0)
        readonly property color menuColor: Colours.layer(Colours.palette.m3surfaceContainerHigh, 1)
        readonly property color menuBorder: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

        visible: root.searchOpen && root.cityResults.length > 0
        z: 20

        x: inputPos.x
        y: inputPos.y - implicitHeight - 7
        width: citySearch.width
        implicitHeight: root.visibleResults * 32 + Tokens.spacing.extraSmall * 2

        color: menuColor
        radius: Tokens.rounding.medium
        border.width: 1
        border.color: menuBorder

        CityResultsList {
            anchors.fill: parent
            anchors.margins: Tokens.spacing.extraSmall
            results: root.cityResults
            selectedName: ""
            onSelected: name => {
                PrayerTimes.setCity(name);
                root.searchOpen = false;
                root.query = "";
            }
        }

        Shape {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -5
            width: 12
            height: 6

            ShapePath {
                strokeColor: cityMenu.menuBorder
                strokeWidth: 1
                fillColor: cityMenu.menuColor
                startX: 0
                startY: 0
                PathLine { x: 6; y: 6 }
                PathLine { x: 12; y: 0 }
                PathLine { x: 0; y: 0 }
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
