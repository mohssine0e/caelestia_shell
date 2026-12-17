import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.dashboard.prayer

Item {
    id: root

    implicitWidth: 960
    implicitHeight: 400

    property bool settingsOpen: false

    readonly property bool showMain: !settingsOpen && PrayerTimes.settingsLoaded
        && PrayerTimes.hasLocation && PrayerTimes.schedule !== null
    readonly property bool showEmpty: !settingsOpen && PrayerTimes.settingsLoaded
        && !PrayerTimes.hasLocation
    readonly property bool showError: !settingsOpen && PrayerTimes.settingsLoaded
        && PrayerTimes.hasLocation && PrayerTimes.schedule === null
        && !PrayerTimes.computing && PrayerTimes.error.length > 0
    readonly property bool showLoading: !settingsOpen && !showMain && !showEmpty && !showError

    Component.onCompleted: PrayerTimes.setTickActive(true)
    Component.onDestruction: PrayerTimes.setTickActive(false)

    Loader {
        anchors.fill: parent
        active: root.settingsOpen
        sourceComponent: settingsComponent
    }

    Component {
        id: settingsComponent

        PrayerSettings {
            onCloseRequested: root.settingsOpen = false
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.topMargin: Tokens.padding.small
        anchors.bottomMargin: Tokens.padding.small
        visible: root.showMain
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                text: PrayerTimes.dateText
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurface
            }

            StyledText {
                visible: PrayerTimes.hijriText.length > 0
                text: "·"
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                visible: PrayerTimes.hijriText.length > 0
                text: PrayerTimes.hijriText
                font: Tokens.font.body.small
                color: Colours.palette.m3primary
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                visible: PrayerTimes.stale
                Layout.maximumWidth: 320
                text: PrayerTimes.error
                font: Tokens.font.label.small
                color: Colours.palette.m3error
                elide: Text.ElideRight
            }

            IconButton {
                visible: PrayerTimes.stale
                type: IconButton.Text
                icon: "refresh"
                onClicked: PrayerTimes.refresh()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Tokens.spacing.medium

            NextPrayerCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 560
            }

            PrayerListCard {
                Layout.preferredWidth: 360
                Layout.fillHeight: true
                onSettingsRequested: root.settingsOpen = true
            }
        }
    }

    PrayerEmptyState {
        anchors.fill: parent
        visible: root.showEmpty
        icon: "location_on"
        title: Tr.tr("Prayer times")
        message: PrayerTimes.locationError.length > 0
            ? PrayerTimes.locationError
            : Tr.tr("Set your location to see prayer times.")
        primaryText: Tr.tr("Set location")
        primaryIcon: "location_on"
        secondaryText: Tr.tr("Use my location")
        secondaryIcon: "my_location"
        busy: PrayerTimes.locating
        onPrimaryClicked: root.settingsOpen = true
        onSecondaryClicked: PrayerTimes.useMyLocation()
    }

    PrayerEmptyState {
        anchors.fill: parent
        visible: root.showError
        icon: "error_outline"
        title: Tr.tr("Couldn't calculate prayer times")
        message: PrayerTimes.error
        primaryText: Tr.tr("Retry")
        secondaryText: Tr.tr("Settings")
        onPrimaryClicked: PrayerTimes.refresh()
        onSecondaryClicked: root.settingsOpen = true
    }

    Item {
        anchors.fill: parent
        visible: root.showLoading

        CircularIndicator {
            anchors.centerIn: parent
            running: parent.visible
            implicitSize: 32
        }
    }
}
