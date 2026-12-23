pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    readonly property var ar: Jobs.ar
    readonly property var strip: (ar && ar.strip) || []
    readonly property string statusKey: (ar && ar.status) || "pending"
    readonly property color statusColour: statusKey === "ok"
        ? Colours.palette.m3primary
        : statusKey === "error"
            ? Colours.palette.m3error
            : Colours.palette.m3tertiary
    property int hoveredStripIndex: -1

    implicitWidth: 960
    implicitHeight: 360

    function pad2(n) {
        return (n < 10 ? "0" : "") + n;
    }

    function fmtDateTime(iso) {
        if (!iso)
            return "—";
        const d = new Date(iso);
        if (isNaN(d.getTime()))
            return "—";
        return `${pad2(d.getDate())}/${pad2(d.getMonth() + 1)} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
    }

    function fmtRelative(sec) {
        const n = Number(sec);
        if (!isFinite(n))
            return "—";
        if (n > -60 && n < 60)
            return "now";
        const abs = Math.abs(n);
        const d = Math.floor(abs / 86400);
        const h = Math.floor((abs % 86400) / 3600);
        const m = Math.floor((abs % 3600) / 60);
        const s = d > 0 ? `${d}d ${h}h` : h > 0 ? `${h}h ${m}m` : `${m}m`;
        return n >= 0 ? `in ${s}` : `${s} ago`;
    }

    function outcomeLabel(o) {
        switch (o) {
        case "claimed":
            return "Credit claimed";
        case "already_claimed":
            return "Already claimed";
        case "logout_failed":
            return "Logout failed";
        case "session_expired":
            return "Session expired — re-login needed";
        case "credit_not_confirmed":
            return "Credit not confirmed";
        case "error":
            return "Error";
        case "missed":
            return "Missed";
        case "pending":
            return "Pending";
        default:
            return o || "unknown";
        }
    }

    readonly property string lastRunText: {
        const r = ar ? ar.last_run : null;
        if (!r)
            return "No runs recorded yet";
        const parts = [outcomeLabel(r.outcome)];
        if (r.beijing_day)
            parts.push(`Beijing day ${r.beijing_day}`);
        if (r.finished_at)
            parts.push(fmtDateTime(r.finished_at));
        return parts.join(" · ");
    }

    readonly property string balanceText: {
        if (!ar || ar.balance === null || ar.balance === undefined)
            return "—";
        return "$" + Number(ar.balance).toFixed(2);
    }

    Component.onCompleted: Jobs.refresh()

    RowLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        // ── AgentRouter daily credit ───────────────────────────────
        StyledRect {
            Layout.fillWidth: true
            Layout.preferredWidth: 580
            Layout.fillHeight: true

            color: Colours.tPalette.m3surfaceContainer
            radius: Tokens.rounding.largeIncreased
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: root.statusKey === "ok" ? "task_alt" : root.statusKey === "error" ? "error_outline" : "schedule"
                        color: root.statusColour
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        text: "AgentRouter daily $25"
                        font: Tokens.font.title.small
                        color: Colours.palette.m3onSurface
                    }

                    StyledRect {
                        implicitWidth: badge.implicitWidth + Tokens.padding.medium
                        implicitHeight: badge.implicitHeight + Tokens.padding.extraSmall
                        radius: Tokens.rounding.full
                        color: Qt.alpha(root.statusColour, 0.15)

                        StyledText {
                            id: badge

                            anchors.centerIn: parent
                            text: root.statusKey === "ok" ? "Claimed" : root.statusKey === "error" ? "Error" : "Pending"
                            font: Tokens.font.label.medium
                            color: root.statusColour
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "refresh"
                        disabled: Jobs.loading
                        onClicked: Jobs.refresh()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    StyledText {
                        text: `Beijing day ${root.ar.today_beijing || "—"}`
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    StyledText {
                        text: "·"
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                        opacity: 0.6
                    }

                    StyledText {
                        text: root.ar.claimed_today ? "Today's credit confirmed" : (root.ar.status_reason || "Not claimed yet")
                        font: Tokens.font.body.small
                        color: root.ar.claimed_today ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    StyledText {
                        text: `Balance ${root.balanceText}`
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurface
                    }
                }

                // 14-day Beijing-day strip (oldest → today)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.spacing.extraSmall
                    spacing: 5

                    Repeater {
                        model: root.strip

                        delegate: Rectangle {
                            required property var modelData
                            required property int index

                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 18

                            radius: Tokens.rounding.small
                            color: modelData.claimed
                                ? Colours.palette.m3primary
                                : modelData.outcome === "error" || modelData.outcome === "missed"
                                    ? Qt.alpha(Colours.palette.m3error, 0.45)
                                    : modelData.outcome === "pending"
                                        ? Qt.alpha(Colours.palette.m3tertiary, 0.45)
                                        : Qt.alpha(Colours.palette.m3outlineVariant, 0.4)
                            border.width: modelData.is_today ? 2 : 0
                            border.color: Colours.palette.m3onSurface
                            opacity: modelData.is_today ? 1 : 0.9

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                onEntered: root.hoveredStripIndex = index
                                onExited: {
                                    if (root.hoveredStripIndex === index)
                                        root.hoveredStripIndex = -1;
                                }
                            }
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const i = root.hoveredStripIndex;
                        if (i >= 0 && root.strip[i])
                            return `${root.strip[i].day} · ${root.outcomeLabel(root.strip[i].outcome)}${root.strip[i].credit_at ? " · " + root.fmtDateTime(root.strip[i].credit_at) : ""}`;
                        return "Last 14 Beijing days — oldest to today";
                    }
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurfaceVariant
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.spacing.extraSmall
                    text: `Last run: ${root.lastRunText}`
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurface
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: !!root.ar.last_run && !!root.ar.last_run.reason
                    text: root.ar.last_run ? `Reason: ${root.ar.last_run.reason}` : ""
                    font: Tokens.font.body.small
                    color: Colours.palette.m3error
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.ar.last_log_line || "No log entries yet"
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurfaceVariant
                    opacity: 0.85
                    elide: Text.ElideRight
                }

                Item {
                    Layout.fillHeight: true
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    IconTextButton {
                        type: IconTextButton.Tonal
                        icon: "play_arrow"
                        text: Jobs.actionRunning ? "Running…" : "Run now"
                        font: Tokens.font.label.medium
                        disabled: Jobs.actionRunning
                        onClicked: Jobs.runService("agentrouter-checkin.service")
                    }

                    IconTextButton {
                        type: IconTextButton.Tonal
                        icon: "sync"
                        text: Jobs.refreshingSite ? "Checking…" : "Refresh from site"
                        font: Tokens.font.label.medium
                        disabled: Jobs.refreshingSite
                        onClicked: Jobs.refreshSite()
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Jobs.actionMessage
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                        elide: Text.ElideRight
                    }
                }
            }
        }

        // ── Scheduled jobs (systemd user timers) ───────────────────
        StyledRect {
            Layout.preferredWidth: 356
            Layout.fillHeight: true

            color: Colours.tPalette.m3surfaceContainer
            radius: Tokens.rounding.largeIncreased
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: "schedule"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        text: "Scheduled jobs"
                        font: Tokens.font.title.small
                        color: Colours.palette.m3onSurface
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    StyledText {
                        text: Jobs.lastUpdated ? `Updated ${root.fmtDateTime(Jobs.lastUpdated)}` : ""
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: Jobs.error.length > 0
                    text: Jobs.error
                    font: Tokens.font.body.small
                    color: Colours.palette.m3error
                    elide: Text.ElideRight
                }

                Repeater {
                    model: Jobs.timers

                    delegate: ColumnLayout {
                        required property var modelData

                        Layout.fillWidth: true
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            Rectangle {
                                Layout.preferredWidth: 8
                                Layout.preferredHeight: 8
                                radius: 4
                                color: modelData.result === "success"
                                    ? Colours.palette.m3primary
                                    : (modelData.result === "failed" || modelData.result === "exit-code" || modelData.result === "signal")
                                        ? Colours.palette.m3error
                                        : Colours.palette.m3outlineVariant
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: modelData.label || modelData.unit
                                font: Tokens.font.label.medium
                                color: Colours.palette.m3onSurface
                                elide: Text.ElideRight
                            }

                            IconButton {
                                type: IconButton.Text
                                icon: "play_arrow"
                                disabled: Jobs.actionRunning || !modelData.activates
                                onClicked: Jobs.runService(modelData.activates)
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8 + Tokens.spacing.small
                            text: modelData.description || modelData.unit
                            font: Tokens.font.body.small
                            color: Colours.palette.m3onSurfaceVariant
                            elide: Text.ElideRight
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8 + Tokens.spacing.small
                            spacing: Tokens.spacing.small

                            StyledText {
                                text: modelData.left_seconds !== null && modelData.left_seconds !== undefined
                                    ? `Next ${root.fmtRelative(modelData.left_seconds)}`
                                    : "Next —"
                                font: Tokens.font.body.small
                                color: Colours.palette.m3onSurface
                            }

                            StyledText {
                                text: "·"
                                font: Tokens.font.body.small
                                color: Colours.palette.m3onSurfaceVariant
                                opacity: 0.6
                            }

                            StyledText {
                                text: modelData.last_iso ? `Last ${root.fmtDateTime(modelData.last_iso)}` : "Never run"
                                font: Tokens.font.body.small
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            StyledText {
                                visible: !!modelData.result
                                text: modelData.result
                                font: Tokens.font.body.small
                                color: modelData.result === "success" ? Colours.palette.m3primary : Colours.palette.m3error
                            }
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: Jobs.timers.length === 0 && !Jobs.loading
                    text: "No user timers found"
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurfaceVariant
                }

                Item {
                    Layout.fillHeight: true
                }
            }
        }
    }
}
