pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import "../../../utils/scripts/prayer.js" as Logic

Item {
    id: root

    required property var row

    readonly property bool passed: row.available && row.epoch_ms <= PrayerTimes.nowMs
    readonly property bool next: PrayerTimes.nextKey === row.key && PrayerTimes.nextDate === row.date
    readonly property bool sunrise: row.isSunrise
    readonly property color textColour: {
        if (!row.available)
            return Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.55);
        if (passed || row.isSunrise)
            return Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.75);
        return Colours.palette.m3onSurface;
    }

    implicitHeight: 34

    StyledRect {
        anchors.fill: parent
        radius: Tokens.rounding.medium
        color: root.next ? Qt.alpha(Colours.palette.m3primary, 0.16) : "transparent"

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.medium
            anchors.rightMargin: Tokens.padding.medium
            spacing: Tokens.spacing.small

            StyledRect {
                visible: root.next
                Layout.preferredWidth: 6
                Layout.preferredHeight: 6
                radius: Tokens.rounding.full
                color: Colours.palette.m3primary
            }

            StyledText {
                text: Tr.tr(Logic.prayerLabel(root.row.key))
                font: root.next
                    ? Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                    : Tokens.font.body.medium
                color: root.textColour
            }

            StyledRect {
                visible: root.row.badge.length > 0
                Layout.preferredWidth: badgeText.implicitWidth + Tokens.padding.small * 2
                Layout.preferredHeight: badgeText.implicitHeight + 2
                radius: Tokens.rounding.extraSmall
                color: root.row.isJumuah
                    ? Qt.alpha(Colours.palette.m3primary, 0.22)
                    : Qt.alpha(Colours.palette.m3outlineVariant, 0.35)

                StyledText {
                    id: badgeText
                    anchors.centerIn: parent
                    text: root.row.badge.length > 0 ? Tr.tr(root.row.badge) : ""
                    font: Tokens.font.label.builders.small.capitalisation(Font.AllUppercase).letterSpacing(0.6).build()
                    color: root.row.isJumuah ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                }
            }

            Item {
                Layout.fillWidth: true
            }

            ColumnLayout {
                spacing: -2

                StyledText {
                    Layout.alignment: Qt.AlignRight
                    text: root.row.timeText
                    font: root.next
                        ? Tokens.font.mono.builders.medium.weight(Font.DemiBold).build()
                        : Tokens.font.mono.medium
                    color: root.textColour
                }

                StyledText {
                    Layout.alignment: Qt.AlignRight
                    visible: root.next && root.row.iqamahText.length > 0
                    text: root.next && root.row.iqamahText.length > 0
                        ? Tr.tr("Iqamah %1").arg(root.row.iqamahText)
                        : ""
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                }
            }
        }
    }
}
