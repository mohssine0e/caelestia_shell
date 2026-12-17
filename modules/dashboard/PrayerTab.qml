import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.dashboard.prayer
import "../../utils/scripts/prayer.js" as CityLogic

Item {
    id: root

    implicitWidth: 960
    implicitHeight: 340

    readonly property bool showMain: PrayerTimes.settingsLoaded
        && PrayerTimes.hasLocation && PrayerTimes.schedule !== null
    readonly property bool showEmpty: PrayerTimes.settingsLoaded
        && !PrayerTimes.hasLocation
    readonly property bool showError: PrayerTimes.settingsLoaded
        && PrayerTimes.hasLocation && PrayerTimes.schedule === null
        && !PrayerTimes.computing && PrayerTimes.error.length > 0
    readonly property bool showLoading: !showMain && !showEmpty && !showError

    property string emptyQuery: ""
    readonly property var emptyResults: CityLogic.searchCities(emptyQuery)

    function selectFromQuery(q: string): void {
        const matches = CityLogic.searchCities(q);
        if (matches.length > 0)
            PrayerTimes.setCity(matches[0].name);
    }

    Component.onCompleted: PrayerTimes.setTickActive(true)
    Component.onDestruction: PrayerTimes.setTickActive(false)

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
            }
        }
    }

    StyledRect {
        anchors.fill: parent
        visible: root.showEmpty

        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.largeIncreased
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

        ColumnLayout {
            anchors.centerIn: parent
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: "location_on"
                color: Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.builders.extraLarge.weight(Font.DemiBold).build()
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Tr.tr("Choose your city")
                font: Tokens.font.title.medium
            }

            CitySearch {
                Layout.preferredWidth: 320
                onQueryEdited: q => root.emptyQuery = q
                onAccepted: q => root.selectFromQuery(q)
            }

            CityResultsList {
                Layout.preferredWidth: 320
                visible: root.emptyResults.length > 0
                results: root.emptyResults
                selectedName: ""
                onSelected: name => PrayerTimes.setCity(name)
            }
        }
    }

    PrayerEmptyState {
        anchors.fill: parent
        visible: root.showError
        icon: "error_outline"
        title: Tr.tr("Couldn't calculate prayer times")
        message: PrayerTimes.error
        primaryText: Tr.tr("Retry")
        onPrimaryClicked: PrayerTimes.refresh()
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
