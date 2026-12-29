pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.components.controls
import qs.components.containers
import qs.services

Item {
    id: root

    required property string activePage
    required property string habitIcon
    required property string habitType
    required property string statusFilter

    signal pageChanged(string page)
    signal captureAccepted(string text)
    signal escapePressed
    signal habitIconSelected(string icon)
    signal habitTypeSelected(string type)
    signal statusFilterSelected(string value)

    // ── Icon lists per type ──────────────────────────────────────
    readonly property var buildIcons: ["block",
        // Engineering & Coding
        "code", "terminal", "build", "engineering", "analytics", "dashboard",
        // Productivity
        "pending", "today", "calendar_today", "trending_up",
        // Health & Wellness
        "directions_run", "fitness_center", "water_drop", "bedtime", "spa", "self_improvement",
        // Learning
        "menu_book", "school", "book", "lightbulb",
        // Focus & Mindfulness
        "balance",
        // Social & Networking
        "group", "handshake", "volunteer_activism",
        // Finance
        "savings", "receipt", "payments", "account_balance",
        // Daily Life
        "restaurant", "local_cafe", "cleaning_services", "home", "pets"]

    readonly property var avoidIcons: ["block", "do_not_disturb", "do_not_disturb_on", "phone_disabled", "wifi_off", "no_food", "no_drinks", "smoke_free", "no_accounts", "cancel", "close", "hourglass_disabled", "mobiledata_off", "visibility_off", "volume_off", "notifications_off"]

    readonly property var habitIcons: root.habitType === "avoid" ? avoidIcons : buildIcons

    // Reset icon when type changes
    onHabitTypeChanged: {
        // If the current icon isn't in the new list, reset to first
        if (root.habitIcons.indexOf(root.habitIcon) === -1) {
            root.habitIconSelected(root.habitIcons[0]);
        }
    }

    implicitHeight: headerColumn.implicitHeight

    function focusCapture() {
        captureField.forceActiveFocus();
    }

    readonly property bool showHabitControls: root.activePage === "daily" && (captureField.activeFocus || captureField.text.length > 0)

    ColumnLayout {
        id: headerColumn
        anchors.fill: parent
        spacing: Tokens.spacing.small

        // ── Top Row: Capture Field + Type + Page Switcher ────
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            // ── Capture Field ──────────────────────────────────
            StyledTextField {
                id: captureField
                Layout.preferredWidth: 500
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: 38
                verticalPadding: Tokens.padding.small
                leadingIcon: root.activePage === "daily" ? root.habitIcon : "checklist"
                borderWidth: 1
                placeholderText: root.activePage === "daily" ? (root.habitType === "avoid" ? Tr.tr("Avoid a habit") : Tr.tr("Add a habit")) : Tr.tr("Capture a task  ·  !link")
                onAccepted: {
                    if (TaskStore.hasTitle(text)) {
                        root.captureAccepted(text);
                        clear();
                    }
                }
                Keys.onEscapePressed: {
                    clear();
                    focus = false;
                    root.escapePressed();
                }
            }

            // ── Status filter ──────────────────────────────────
            BtnSwitcher {
                Layout.alignment: Qt.AlignVCenter
                model: [
                    { icon: "format_list_bulleted", text: Tr.tr("All"), value: "all" },
                    { icon: "pending", text: Tr.tr("Active"), value: "active" },
                    { icon: "task_alt", text: Tr.tr("Done"), value: "done" }
                ]
                currentValue: root.statusFilter
                onActivated: value => root.statusFilterSelected(value)
                showOnlyActiveText: false
                givenHeight: 38
            }

            // ── Spacer ──────────────────────────────────────────
            Item {
                Layout.fillWidth: true
            }

            // ── Page Switcher ──────────────────────────────────
            BtnSwitcher {
                id: pageSwitch
                Layout.alignment: Qt.AlignVCenter
                model: [
                    {
                        icon: "checklist",
                        text: "Tasks",
                        value: "tasks"
                    },
                    {
                        icon: "wb_sunny",
                        text: "Daily",
                        value: "daily"
                    }
                ]
                currentValue: root.activePage
                onActivated: val => root.pageChanged(val)
                showOnlyActiveText: true
                givenHeight: 38
            }
        }

        // ── Capture preview ────────────────────────────────────
        // While typing a capture this previews what the #/! prefixes will
        // store. The row is removed from the layout when there is nothing to
        // preview, so no empty line is left above the list.
        StyledText {
            id: hintLine

            Layout.fillWidth: true

            readonly property var parsed: TaskStore.previewCapture(captureField.text)
            readonly property bool hasParsed: captureField.text.length > 0 && (parsed.link || "") !== ""

            visible: hasParsed

            text: {
                if (!hasParsed)
                    return "";
                const bits = [];
                if ((parsed.link || "") !== "")
                    bits.push(parsed.link);
                return bits.join("  ·  ");
            }
            color: Colours.palette.m3primary
            opacity: 0.75
            font: Tokens.font.label.small
            elide: Text.ElideRight
        }

        // ── Bottom Row: Habit type + Icon Picker ────────────────
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: root.showHabitControls ? 38 : 0
            visible: root.showHabitControls
            opacity: root.showHabitControls ? 1 : 0
            spacing: Tokens.spacing.small
            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
            Behavior on Layout.preferredHeight {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            // ── Habit Type Switcher (daily only) ───────────────
            BtnSwitcher {
                id: habitTypeSwitch
                Layout.alignment: Qt.AlignVCenter
                givenHeight: 38
                model: [
                    {
                        icon: "build",
                        text: Tr.tr("Build"),
                        value: "build"
                    },
                    {
                        icon: "block",
                        text: Tr.tr("Avoid"),
                        value: "avoid"
                    }
                ]
                currentValue: root.habitType
                onActivated: {
                    root.habitType = value;
                    root.habitTypeSelected(value);
                }
                showOnlyActiveText: true
            }

            // ── Icon Picker ────────────────────────────────────
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                ListView {
                    id: iconListView
                    anchors {
                        fill: parent
                        margins: 2
                    }
                    orientation: ListView.Horizontal
                    spacing: Tokens.spacing.small
                    clip: true

                    snapMode: ListView.SnapToItem
                    highlightMoveDuration: 200
                    boundsBehavior: Flickable.StopAtBounds
                    flickDeceleration: 2500
                    maximumFlickVelocity: 900

                    model: root.habitIcons

                    delegate: Rectangle {
                        required property string modelData
                        required property int index

                        readonly property bool selected: modelData === root.habitIcon

                        width: 36
                        height: iconListView.height - 4
                        radius: Tokens.rounding.small
                        color: selected ? Colours.palette.m3primary : iconHover.hovered ? Colours.tPalette.m3surfaceContainerHigh : "transparent"
                        Behavior on color {
                            CAnim {}
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: modelData
                            fontStyle: Tokens.font.icon.medium
                            color: selected ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
                            Behavior on color {
                                CAnim {}
                            }
                        }

                        HoverHandler {
                            id: iconHover
                            enabled: !iconListView.moving
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.habitIconSelected(modelData)
                            enabled: !iconListView.moving
                        }
                    }
                }

                // ── Left Shadow Edge ─────────────────────────────
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 16
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop {
                            position: 0.0
                            color: Colours.tPalette.m3surfaceContainerLow
                        }
                        GradientStop {
                            position: 1.0
                            color: "transparent"
                        }
                    }
                    visible: iconListView.contentX > 0
                }

                // ── Right Shadow Edge ────────────────────────────
                Rectangle {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 16
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop {
                            position: 0.0
                            color: "transparent"
                        }
                        GradientStop {
                            position: 1.0
                            color: Colours.tPalette.m3surfaceContainerLow
                        }
                    }
                    visible: iconListView.contentX < iconListView.contentWidth - iconListView.width
                }
            }
        }
    }
}
