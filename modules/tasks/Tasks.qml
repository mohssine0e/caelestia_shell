pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

FocusScope {
    id: root
    focus: active
    width: 1040
    height: 720
    implicitWidth: 1040
    implicitHeight: 720

    signal closeRequested()

    // ── Root key handler ─────────────────────────────────────────
    // Only handles keys that should work globally (not when typing).
    Keys.onPressed: event => {
        // Q — quick page switch (only when no text field has focus)
        if (event.key === Qt.Key_Q && !root.inputActive) {
            if (root.activePage === "tasks") {
                root.activePage = "daily"
                dailyHabitsList.forceActiveFocus()
            } else {
                root.activePage = "tasks"
                taskList.forceActiveFocus()
            }
            event.accepted = true
            return
        }

        // "/" — focus the capture field
        if (event.key === Qt.Key_Slash && !root.inputActive) {
            tasksHeader.focusCapture()
            event.accepted = true
            return
        }

        event.accepted = false
    }

    // ── Escape at the root closes the popout ─────────────────────
    // Text fields inside will consume Escape first (via event.accepted).
    Keys.onEscapePressed: event => {
        if (root.inputActive) {
            // A text field owns Escape; let it handle it.
            event.accepted = false
            return
        }
        root.closeRequested()
        event.accepted = true
    }

    // ── Background click catcher ─────────────────────────────────
    MouseArea {
        anchors.fill: parent
        onPressed: {
            if (root.activePage === "tasks")
                taskList.forceActiveFocus()
            else if (root.activePage === "daily")
                dailyHabitsList.forceActiveFocus()
        }
    }

    // When embedded as a dashboard tab, only take keyboard focus while the tab
    // is actually the active one, so switching tabs does not steal keys.
    onActiveChanged: {
        root._syncActive()
        if (active) {
            Qt.callLater(() => {
                if (root.activePage === "tasks")
                    taskList.forceActiveFocus()
                else if (root.activePage === "daily")
                    dailyHabitsList.forceActiveFocus()
            })
        }
    }

    property string activePage: "tasks"
    property string statusFilter: "all"
    property string searchQuery: ""
    property string categoryFilter: "all"
    property string habitType: "build"
    property string habitIcon: "task_alt"

    property var timeUntilReset: ({ hours: 0, mins: 0 })
    // True while the popout is actually open (set by Wrapper).
    property bool active: false

    function updateTimeLeft() {
        const now = new Date()
        const resetHour = 2
        let end = new Date(now.getFullYear(), now.getMonth(), now.getDate(), resetHour, 0, 0, 0)
        if (now >= end)
            end.setDate(end.getDate() + 1)
        const diffMs = Math.max(0, end - now)
        const diffMins = Math.floor(diffMs / 60000)
        const hours = Math.floor(diffMins / 60)
        const mins = diffMins % 60
        timeUntilReset = { hours: hours, mins: mins }
    }

    // Only tick while the tab/popout is open.
    function _syncActive(): void {
        if (active) {
            root.updateTimeLeft()
            timeTrackerTimer.restart()
        } else {
            timeTrackerTimer.stop()
        }
    }

    Timer {
        id: timeTrackerTimer
        interval: 30000
        running: false
        repeat: true
        onTriggered: root.updateTimeLeft()
    }

    // ── True while any text field has focus ──────────────────────
    readonly property Item focusItem: Window.activeFocusItem
    readonly property bool inputActive: focusItem?.cursorPosition !== undefined

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.medium

        // ── Header (capture field + switchers) ───────────────────
        TasksHeader {
            id: tasksHeader

            Layout.fillWidth: true
            activePage: root.activePage
            habitIcon: root.habitIcon
            habitType: root.habitType

            onHabitTypeSelected: type => root.habitType = type
            onHabitIconSelected: icon => root.habitIcon = icon
            onPageChanged: page => root.activePage = page

            onEscapePressed: {
                (root.activePage === "tasks" ? taskList : dailyHabitsList).forceActiveFocus()
            }

            onCaptureAccepted: text => {
                if (root.activePage === "daily")
                    dailyHabitsList.addTask(text, root.habitIcon, root.habitType)
                else
                    taskList.addTask(text)
            }
        }

        // ── Separator ────────────────────────────────────────────
        StyledRect {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Colours.palette.m3outlineVariant
            opacity: 0.4
        }

        // ── Status filter + search ───────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            BtnSwitcher {
                id: statusFilterSwitcher
                Layout.alignment: Qt.AlignVCenter
                model: [
                    { icon: "format_list_bulleted", text: Tr.tr("All"), value: "all" },
                    { icon: "pending", text: Tr.tr("Active"), value: "active" },
                    { icon: "task_alt", text: Tr.tr("Done"), value: "done" }
                ]
                currentValue: root.statusFilter
                onActivated: value => root.statusFilter = value
                showOnlyActiveText: false
                givenHeight: 40
            }

            // Category: "all" plus every distinct #category in the list.
            // Same SplitButton + Variants idiom as StorageCard.
            SplitButton {
                type: SplitButton.Tonal
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: 120
                fallbackIcon: "tag"
                fallbackText: Tr.tr("Category")
                menuItems: categoryVariants.instances
                active: categoryVariants.instances.find(m => m.value === root.categoryFilter)
                    ?? categoryVariants.instances[0] ?? null
                menu.onItemSelected: item => root.categoryFilter = (item as CategoryItem).value

                Variants {
                    id: categoryVariants
                    model: root.activePage === "tasks"
                        ? taskList.categoryOptions
                        : dailyHabitsList.categoryOptions

                    CategoryItem {}
                }

                component CategoryItem: MenuItem {
                    required property var modelData
                    text: modelData.text
                    value: modelData.value
                    activeIcon: "tag"
                }
            }

            // Daily: completions today + countdown to 2am reset
            RowLayout {
                visible: root.activePage === "daily"
                spacing: Tokens.spacing.small
                Layout.alignment: Qt.AlignVCenter

                MaterialIcon {
                    text: "local_fire_department"
                    fontStyle: Tokens.font.icon.small
                    color: Colours.palette.m3primary
                    fill: dailyHabitsList.doneCount > 0 ? 1 : 0
                }
                StyledText {
                    text: Tr.tr("%1 / %2 today").arg(dailyHabitsList.doneCount).arg(dailyHabitsList.tasks.length)
                    font: Tokens.font.label.medium
                    color: Colours.palette.m3onSurfaceVariant
                }
                StyledText {
                    text: root.timeUntilReset.hours > 0
                          ? Tr.tr("resets in %1h %2m").arg(root.timeUntilReset.hours).arg(root.timeUntilReset.mins)
                          : Tr.tr("resets in %1m").arg(root.timeUntilReset.mins)
                    font: Tokens.font.body.small
                    color: Colours.palette.m3outline
                }
            }

            Item { Layout.fillWidth: true }

            // Search
            StyledTextField {
                implicitHeight: statusFilterSwitcher.givenHeight
                verticalPadding: Tokens.padding.small
                Layout.alignment: Qt.AlignVCenter

                Layout.preferredWidth: 250
                leadingIcon: "search"
                placeholderText: root.activePage === "daily" ? Tr.tr("Search habits") : Tr.tr("Search tasks")
                text: root.searchQuery
                onTextChanged: root.searchQuery = text

                onAccepted: {
                    focus = false
                    clear()
                    Qt.callLater(() => {
                        (root.activePage === "tasks" ? taskList : dailyHabitsList).forceActiveFocus()
                    })
                }

                Keys.onEscapePressed: {
                    clear()
                    focus = false
                    Qt.callLater(() => {
                        (root.activePage === "tasks" ? taskList : dailyHabitsList).forceActiveFocus()
                    })
                }
            }
        }

        // ── Separator ────────────────────────────────────────────
        StyledRect {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Colours.palette.m3outlineVariant
            opacity: 0.4
        }

        // ── Daily Focus & Deadlines Banner ───────────────────────
        DailyFocusBanner {
            id: dailyFocusBanner
            visible: root.activePage === "tasks"
        }

        // ── Task list ────────────────────────────────────────────
        TaskList {
            id: taskList
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.activePage === "tasks"
            focus: root.activePage === "tasks"
            dataType: "tasks"
            statusFilter: root.statusFilter
            searchQuery: root.searchQuery
            categoryFilter: root.categoryFilter
        }

        // ── Habit list ───────────────────────────────────────────
        TaskList {
            id: dailyHabitsList
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.activePage === "daily"
            focus: root.activePage === "daily"
            dataType: "habits"
            statusFilter: root.statusFilter
            searchQuery: root.searchQuery
            categoryFilter: root.categoryFilter
        }

        }

}
