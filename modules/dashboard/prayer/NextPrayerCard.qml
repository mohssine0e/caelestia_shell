import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import "../../../utils/scripts/prayer.js" as Logic

StyledRect {
    id: root

    readonly property color countdownColour: PrayerTimes.countdownUrgent
        ? Colours.palette.m3error
        : Colours.palette.m3onSurface

    readonly property string dateText: {
        const day = PrayerTimes.todayDay;
        if (!day)
            return "";
        const parts = day.date.split("-").map(Number);
        if (parts.length !== 3)
            return day.date;
        const d = new Date(parts[0], parts[1] - 1, parts[2]);
        return Tr.formatDateTime(d, "dddd, d MMMM yyyy");
    }
    readonly property bool isArabicLocale: String(Tr.locale.name || "").toLowerCase().indexOf("ar") === 0
    readonly property string hijriText: PrayerTimes.settings.display.show_hijri && PrayerTimes.todayDay
        ? Logic.hijriText(PrayerTimes.todayDay, PrayerTimes.settings, isArabicLocale)
        : ""

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.largeIncreased
    border.width: 1
    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.large

        spacing: 0

        RowLayout {
            id: dateRow
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.extraSmall
            spacing: Tokens.spacing.small

            Item { Layout.fillWidth: true }

            StyledText {
                text: root.dateText
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                visible: root.hijriText.length > 0
                text: "·"
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
                opacity: 0.7
            }

            StyledText {
                visible: root.hijriText.length > 0
                text: root.hijriText
                font: Tokens.font.body.small
                color: Colours.palette.m3primary
            }

            Item { Layout.fillWidth: true }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.spacing.extraSmall

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 5
                        visible: PrayerTimes.nextIsTomorrow
                        text: Tr.tr("Tomorrow")
                        font: Tokens.font.label.builders.small.capitalisation(Font.AllUppercase).letterSpacing(1.2).build()
                        color: Colours.palette.m3onSurfaceVariant
                        opacity: 0.85
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 5
                        visible: PrayerTimes.nextIsTomorrow
                        text: "·"
                        font: Tokens.font.body.medium
                        color: Colours.palette.m3onSurfaceVariant
                        opacity: 0.7
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignBottom
                        text: PrayerTimes.nextKey.length > 0 ? Tr.tr(Logic.prayerLabel(PrayerTimes.nextKey)) : "—"
                        font: Tokens.font.headline.builders.large.weight(Font.Bold).build()
                        color: Colours.palette.m3onSurface
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 5
                        text: PrayerTimes.nextTimeText
                        font: Tokens.font.body.medium
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    StyledText {
                        visible: PrayerTimes.nextKey === "jumuah"
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 5
                        text: Tr.tr("replaces Dhuhr")
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    StyledText {
                        visible: PrayerTimes.nextMuted
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 5
                        text: Tr.tr("Muted")
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 0

                    StyledText {
                        Layout.alignment: Qt.AlignBaseline
                        text: PrayerTimes.countdownParts.sign + PrayerTimes.countdownParts.hours
                        font: Tokens.font.mono.builders.large.scale(1.9).weight(Font.DemiBold).build()
                        color: root.countdownColour
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignBaseline
                        text: ":"
                        font: Tokens.font.mono.builders.large.scale(1.45).weight(Font.DemiBold).build()
                        color: root.countdownColour
                        opacity: 0.8
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignBaseline
                        text: PrayerTimes.countdownParts.minutes
                        font: Tokens.font.mono.builders.large.scale(1.55).weight(Font.DemiBold).build()
                        color: root.countdownColour
                    }

                    StyledText {
                        visible: PrayerTimes.countdownParts.showSeconds
                        Layout.alignment: Qt.AlignBaseline
                        text: ":"
                        font: Tokens.font.mono.builders.large.scale(1.2).weight(Font.DemiBold).build()
                        color: root.countdownColour
                        opacity: 0.8
                    }

                    StyledText {
                        visible: PrayerTimes.countdownParts.showSeconds
                        Layout.alignment: Qt.AlignBaseline
                        text: PrayerTimes.countdownParts.seconds
                        font: Tokens.font.mono.builders.large.scale(1.25).weight(Font.DemiBold).build()
                        color: root.countdownColour
                    }
                }
            }
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: 14

            StyledRect {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                implicitHeight: 4
                radius: Tokens.rounding.full
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.35)
            }

            StyledRect {
                visible: PrayerTimes.progress > 0
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width * PrayerTimes.progress
                implicitHeight: 4
                radius: Tokens.rounding.full
                color: Colours.palette.m3primary
            }

            StyledRect {
                visible: PrayerTimes.progress > 0
                anchors.verticalCenter: parent.verticalCenter
                width: 12
                height: 12
                radius: Tokens.rounding.full
                color: Colours.palette.m3primary
                x: Math.max(0, Math.min(parent.width - width, parent.width * PrayerTimes.progress - width / 2))
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall

            StyledText {
                visible: PrayerTimes.previousKey.length > 0
                text: PrayerTimes.previousKey.length > 0
                    ? `${Tr.tr(Logic.prayerLabel(PrayerTimes.previousKey))} ${PrayerTimes.previousTimeText}`
                    : ""
                font: Tokens.font.label.small
                color: Colours.palette.m3onSurfaceVariant
            }

            Item { Layout.fillWidth: true }

            StyledText {
                visible: PrayerTimes.nextKey.length > 0
                text: PrayerTimes.nextKey.length > 0
                    ? `${Tr.tr(Logic.prayerLabel(PrayerTimes.nextKey))} ${PrayerTimes.nextTimeText}`
                    : ""
                font: Tokens.font.label.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            implicitHeight: 1
            color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: PrayerTimes.footerText
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
            }

            StyledText {
                visible: PrayerTimes.stale
                Layout.maximumWidth: 160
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
    }
}
