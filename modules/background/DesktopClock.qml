pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.State
import qs.components
import qs.services
import qs.utils

Item {
    id: root

    required property Item wallpaper
    required property real absX
    required property real absY

    property real clockScale: Config.background.desktopClock.scale
    readonly property bool bgEnabled: Config.background.desktopClock.background.enabled
    readonly property bool blurEnabled: bgEnabled && Config.background.desktopClock.background.blur && !RuntimeState.gameMode
    readonly property bool invertColors: Config.background.desktopClock.invertColors
    readonly property bool useLightSet: Colours.mode === ColoursImpl.Light ? !invertColors : invertColors
    readonly property color safePrimary: useLightSet ? Colours.palette.primaryContainer : Colours.palette.primary
    readonly property color safeSecondary: useLightSet ? Colours.palette.secondaryContainer : Colours.palette.secondary
    readonly property color safeTertiary: useLightSet ? Colours.palette.tertiaryContainer : Colours.palette.tertiary

    // After this hour the line reports the day's progress instead of the hours
    // left. Change the hour here to move the switch.
    readonly property int eveningHour: 18
    readonly property bool showEvening: Time.hours >= root.eveningHour

    property int tasksDone: 0
    property int tasksDue: 0

    FileView {
        id: tasksFile

        readonly property string newPath: `${Paths.data}/tasks/tasks.json`
        readonly property string legacyPath: `${Paths.home}/tasks.json`
        path: newPath
        preload: true
        watchChanges: true
        printErrors: false

        onLoadFailed: err => {
            // Before first migration the file still lives in $HOME.
            if (err === FileViewError.FileNotFound && path !== legacyPath)
                path = legacyPath;
        }

        onLoaded: {
            try {
                const list = JSON.parse(text());
                if (!Array.isArray(list))
                    return;
                let done = 0;
                let due = 0;
                for (const t of list) {
                    if (!t || typeof t.done !== "boolean")
                        continue;
                    if (t.done)
                        done++;
                    else
                        due++;
                }
                root.tasksDone = done;
                root.tasksDue = due;
            } catch (e) {
                // Unreadable file: keep whatever was counted last.
            }
        }
    }

    // Minutes from now until midnight. Time ticks every second, so this needs no
    // timer of its own.
    readonly property int minutesLeftToday: {
        const d = Time.date;
        return Math.max(0, 24 * 60 - (d.getHours() * 60 + d.getMinutes()));
    }

    readonly property string timeLeftText: {
        const mins = root.minutesLeftToday;
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        let text;
        if (h === 0)
            text = Tr.tr("Left for today: %1min").arg(m);
        else if (m === 0)
            text = Tr.tr("Left for today: %1h").arg(h);
        else
            text = Tr.tr("Left for today: %1h.%2min").arg(h).arg(m);

        // In the evening the hours left stay, with the day's progress appended.
        if (root.showEvening) {
            if (root.tasksDue === 0 && root.tasksDone > 0)
                text += "  ·  " + Tr.tr("%1 done · all clear").arg(root.tasksDone);
            else
                text += "  ·  " + Tr.tr("%1 done · %2 due").arg(root.tasksDone).arg(root.tasksDue);
        }
        return text;
    }

    implicitWidth: layoutColumn.implicitWidth + (Tokens.padding.large * 4 * root.clockScale)
    implicitHeight: layoutColumn.implicitHeight + (Tokens.padding.extraLargeIncreased * root.clockScale)

    Item {
        id: clockContainer

        anchors.fill: parent

        layer.enabled: Config.background.desktopClock.shadow.enabled
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "black"
            shadowOpacity: Config.background.desktopClock.shadow.opacity
            shadowBlur: Config.background.desktopClock.shadow.blur
        }

        Loader {
            asynchronous: true
            anchors.fill: parent
            active: root.blurEnabled

            sourceComponent: MultiEffect {
                source: ShaderEffectSource {
                    sourceItem: root.wallpaper
                    sourceRect: Qt.rect(root.absX, root.absY, root.width, root.height)
                }
                maskSource: backgroundPlate
                maskEnabled: true
                blurEnabled: true
                blur: 1
                blurMax: 64
                autoPaddingEnabled: false
            }
        }

        StyledRect {
            id: backgroundPlate

            visible: root.bgEnabled
            anchors.fill: parent
            radius: Tokens.rounding.extraLarge * root.clockScale
            opacity: Config.background.desktopClock.background.opacity
            color: Colours.palette.surface

            layer.enabled: root.blurEnabled
        }

        ColumnLayout {
            id: layoutColumn

            anchors.centerIn: parent
            spacing: Tokens.spacing.small * root.clockScale

            RowLayout {
                id: layout

                Layout.alignment: Qt.AlignHCenter
                spacing: Tokens.spacing.large * root.clockScale

                RowLayout {
                    spacing: Tokens.spacing.small

                    StyledText {
                        text: Time.hourStr
                        font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * 3 * root.clockScale).weight(Font.Bold).build()
                        color: root.safePrimary
                    }

                    StyledText {
                        text: ":"
                        font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * 3 * root.clockScale).build()
                        color: root.safeTertiary
                        opacity: 0.8
                        Layout.topMargin: -Tokens.padding.large * 1.5 * root.clockScale
                    }

                    StyledText {
                        text: Time.minuteStr
                        font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * 3 * root.clockScale).weight(Font.Bold).build()
                        color: root.safeSecondary
                    }

                    Loader {
                        asynchronous: true
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: Tokens.padding.large * 1.4 * root.clockScale

                        active: Units.twelveHourClock
                        visible: active

                        sourceComponent: StyledText {
                            text: Time.amPmStr
                            font: Tokens.font.clock.size(Tokens.font.title.medium.pointSize * root.clockScale).build()
                            color: root.safeSecondary
                        }
                    }
                }

                StyledRect {
                    Layout.fillHeight: true
                    Layout.preferredWidth: 4 * root.clockScale
                    Layout.topMargin: Tokens.spacing.large * root.clockScale
                    Layout.bottomMargin: Tokens.spacing.large * root.clockScale
                    radius: Tokens.rounding.full
                    color: root.safePrimary
                    opacity: 0.8
                }

                ColumnLayout {
                    spacing: 0

                    StyledText {
                        text: Time.format("MMMM").toUpperCase()
                        font: Tokens.font.clock.size(Tokens.font.title.medium.pointSize * root.clockScale).letterSpacing(4).weight(Font.Bold).build()
                        color: root.safeSecondary
                    }

                    StyledText {
                        text: Time.format("dd")
                        font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * root.clockScale).letterSpacing(2).weight(Font.Medium).build()
                        color: root.safePrimary
                    }

                    StyledText {
                        text: Time.format("dddd")
                        font: Tokens.font.clock.size(Tokens.font.body.large.pointSize * root.clockScale).letterSpacing(2).build()
                        color: root.safeSecondary
                    }
                }
            }

            // Quiet line under the clock: hours and minutes until midnight.
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: root.timeLeftText
                font: Tokens.font.clock.size(Tokens.font.body.medium.pointSize * root.clockScale).letterSpacing(1.5).build()
                color: root.safeSecondary
                opacity: 0.75
            }
        }
    }

    Behavior on clockScale {
        Anim {}
    }

    Behavior on implicitWidth {
        Anim {
            type: Anim.StandardSmall
        }
    }
}
