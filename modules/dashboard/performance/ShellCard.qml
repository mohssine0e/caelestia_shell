pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls

StyledRect {
    id: root

    required property bool monitoring
    property var sample: null
    property bool failed: false
    property bool expanded: false

    function percent(value): string {
        return value == null || sample?.cpu == null ? "…" : value.toFixed(1) + "%";
    }

    function memory(kib): string {
        return kib == null ? "…" : Math.round(kib / 1024) + " MiB";
    }

    implicitWidth: Tokens.sizes.dashboard.perfHeroCardWidth
    implicitHeight: column.implicitHeight + Tokens.padding.medium * 2
    color: Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.extraLarge
    border.width: 1
    border.color: Qt.alpha(Colours.palette.outlineVariant, 0.7)

    onMonitoringChanged: {
        if (!monitoring) {
            history.clear();
            sample = null;
            failed = false;
        }
    }

    CircularBuffer {
        id: history
        capacity: 30
    }

    Process {
        running: root.monitoring
        command: ["python3", "-u", Quickshell.shellPath("scripts/shell_monitor.py"), String(Quickshell.processId)]
        stdout: SplitParser {
            onRead: data => {
                if (!root.monitoring || !data)
                    return;
                try {
                    root.sample = JSON.parse(data);
                    if (root.sample.cpu !== null)
                        history.push(root.sample.cpu);
                    root.failed = false;
                } catch (e) {
                    root.failed = true;
                }
            }
        }
        onExited: {
            if (root.monitoring)
                root.failed = true;
        }
    }

    ColumnLayout {
        id: column

        anchors.centerIn: parent
        width: parent.width - Tokens.padding.large * 2
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: "terminal"
                color: Colours.palette.primary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                text: Tr.tr("Shell")
                font: Tokens.font.title.medium
            }

            SparklineItem {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                line1: history
                line1Color: Colours.palette.primary
                line1FillAlpha: 0.16
                slideProgress: 1
                historyLength: history.capacity
                maxValue: Math.max(10, history.maximum * 1.15)
            }

            StyledText {
                visible: !root.failed
                text: root.percent(root.sample?.cpu) + " CPU"
                color: Colours.palette.primary
                font: Tokens.font.title.medium
            }

            StyledText {
                text: root.failed ? Tr.tr("Monitor unavailable") : root.memory(root.sample?.kib)
                font: Tokens.font.body.medium
                color: Colours.palette.onSurfaceVariant
            }

            IconButton {
                icon: root.expanded ? "expand_less" : "expand_more"
                font: Tokens.font.icon.medium
                padding: Tokens.padding.extraSmall
                inactiveColour: Colours.palette.surfaceContainerHigh
                onClicked: root.expanded = !root.expanded
            }
        }

        RowLayout {
            visible: root.expanded && !!root.sample && !root.failed
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            Repeater {
                model: [Tr.tr("Main"), Tr.tr("Rendering"), Tr.tr("Workers")]
                delegate: StyledText {
                    required property int index
                    required property string modelData
                    text: modelData + "  " + root.percent(root.sample?.lanes[["ui", "render", "workers"][index]])
                    font: Tokens.font.body.medium
                    color: Colours.palette.onSurface
                }
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: (root.sample?.threads ?? 0) + " " + Tr.tr("threads")
                font: Tokens.font.body.small
                color: Colours.palette.onSurfaceVariant
            }
        }

        Repeater {
            model: root.expanded && !root.failed ? root.sample?.helpers ?? [] : []
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true

                StyledText {
                    Layout.fillWidth: true
                    text: modelData.name
                    font: Tokens.font.body.medium
                }
                StyledText {
                    text: root.percent(modelData.cpu) + " CPU   ·   " + root.memory(modelData.kib)
                    font: Tokens.font.body.medium
                    color: Colours.palette.secondary
                }
            }
        }

        StyledText {
            visible: root.expanded && !root.failed
            Layout.fillWidth: true
            text: Tr.tr("100% CPU = one core. QML shares shell RAM. Active helpers are listed separately.")
            wrapMode: Text.WordWrap
            font: Tokens.font.body.small
            color: Colours.palette.onSurfaceVariant
        }
    }
}
