pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.utils

// Compact read-only view of the task list and today's focus note for the
// Dashboard tab. Clicking opens the tasks popout.
Item {
    id: root

    required property ScreenState screenState

    readonly property string tasksPath: `${Paths.data}/tasks/tasks.json`
    readonly property string legacyTasksPath: `${Paths.home}/tasks.json`
    readonly property string focusPath: `${Paths.data}/tasks/daily_focus.json`
    readonly property string legacyFocusPath: `${Paths.home}/daily_focus.json`

    property var tasks: []
    property string focusTitle: ""
    property string focusLine: ""

    // Pinned first, then list order; only not-done tasks.
    readonly property var activeTasks: {
        const out = [];
        for (const t of root.tasks) {
            if (t && !t.done && String(t.title || "").trim().length > 0)
                out.push(t);
        }
        out.sort((a, b) => (b.pinned ? 1 : 0) - (a.pinned ? 1 : 0));
        return out;
    }

    anchors.fill: parent
    anchors.margins: Tokens.padding.large

    function openTasks(): void {
        root.screenState.dashboard = false;
        root.screenState.tasks = true;
    }

    FileView {
        id: tasksFile

        path: root.tasksPath
        preload: true
        watchChanges: true
        printErrors: false

        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound && path !== root.legacyTasksPath)
                path = root.legacyTasksPath;
        }

        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                root.tasks = Array.isArray(parsed) ? parsed : [];
            } catch (e) {
                root.tasks = [];
            }
        }
        onFileChanged: reload()
    }

    FileView {
        id: focusFile

        path: root.focusPath
        preload: true
        watchChanges: true
        printErrors: false

        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound && path !== root.legacyFocusPath)
                path = root.legacyFocusPath;
        }

        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                const groups = Array.isArray(parsed.groups) ? parsed.groups : [];
                let group = groups.find(g => g.id === parsed.activeNoteId);
                if (!group)
                    group = groups.find(g => g.id === "today") ?? groups[0] ?? null;
                root.focusTitle = group ? String(group.title || "") : "";
                const note = group ? String(group.note || "") : "";
                const line = note.split(/\r?\n/).map(l => l.trim()).find(l => l.length > 0) ?? "";
                root.focusLine = line;
            } catch (e) {
                root.focusTitle = "";
                root.focusLine = "";
            }
        }
        onFileChanged: reload()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "checklist"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.builders.medium.weight(Font.DemiBold).build()
            }

            StyledText {
                text: Tr.tr("Tasks")
                font: Tokens.font.title.medium
                color: Colours.palette.m3onSurface
            }

            StyledText {
                visible: root.activeTasks.length > 0
                text: Tr.tr("%1 active").arg(root.activeTasks.length)
                font: Tokens.font.label.small
                color: Colours.palette.m3onSurfaceVariant
            }

            Item {
                Layout.fillWidth: true
            }

            IconButton {
                type: IconButton.Tonal
                icon: "open_in_full"
                onClicked: root.openTasks()
            }
        }

        // Today's focus note, first line only.
        RowLayout {
            Layout.fillWidth: true
            visible: root.focusLine.length > 0
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "wb_sunny"
                color: Colours.palette.m3tertiary
                fontStyle: Tokens.font.icon.small
            }

            StyledText {
                Layout.fillWidth: true
                text: root.focusTitle.length > 0
                    ? `${root.focusTitle}: ${root.focusLine}`
                    : root.focusLine
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.activeTasks.length === 0
            text: Tr.tr("All caught up")
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
        }

        Repeater {
            model: root.activeTasks.slice(0, 3)

            RowLayout {
                required property var modelData

                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: "radio_button_unchecked"
                    color: modelData.pinned ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.small
                }

                StyledText {
                    Layout.fillWidth: true
                    text: modelData.title || ""
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurface
                    elide: Text.ElideRight
                }

                StyledText {
                    visible: (modelData.minutes || 0) > 0
                    text: modelData.minutes ? `${modelData.minutes}m` : ""
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.activeTasks.length > 3
            text: Tr.tr("+%1 more").arg(root.activeTasks.length - 3)
            font: Tokens.font.label.small
            color: Colours.palette.m3onSurfaceVariant
        }

        Item {
            Layout.fillHeight: true
        }
    }

    TapHandler {
        onTapped: root.openTasks()
    }
}
