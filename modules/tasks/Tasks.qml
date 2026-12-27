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
    focus: true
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

    Component.onCompleted: {
        Qt.callLater(() => {
            if (root.activePage === "tasks")
                taskList.forceActiveFocus()
            else if (root.activePage === "daily")
                dailyHabitsList.forceActiveFocus()
        })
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

    // Last 7 habit days (oldest first), each with how many habits were done
    // that day. Uses the same 2am habit-day boundary as DataManager.
    property date dayTick: new Date()
    readonly property var habitWeek: {
        root.dayTick; // re-evaluate when the day changes
        const resetHour = 2;
        const now = new Date();
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate(), resetHour);
        if (now < today)
            today.setDate(today.getDate() - 1);
        const tasks = dailyHabitsList.tasks || [];
        const days = [];
        const fmt = d => d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
        for (let i = 6; i >= 0; i--) {
            const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() - i, resetHour);
            const key = fmt(d);
            let count = 0;
            let total = 0;
            for (const t of tasks) {
                if (!t)
                    continue;
                const floor = t.createdAt ? new Date(t.createdAt) : null;
                // Avoid counting a habit before it existed.
                if (floor) {
                    const created = new Date(floor.getFullYear(), floor.getMonth(), floor.getDate(), resetHour);
                    if (floor.getHours() < resetHour)
                        created.setDate(created.getDate() - 1);
                    if (fmt(created) > key)
                        continue;
                }
                total++;
                const dates = Array.isArray(t.completionDates) ? t.completionDates : [];
                const inHistory = dates.indexOf(key) !== -1;
                const done = t.type === "avoid" ? !inHistory : inHistory;
                if (done)
                    count++;
            }
            days.push({
                key: key,
                label: d.toLocaleDateString(Tr.locale, "ddd"),
                count: count,
                total: total,
                isToday: i === 0
            });
        }
        return days;
    }

    function updateTimeLeft() {
        const now = new Date()
        root.dayTick = now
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

    // Only tick while the popout is open (it stays loaded but hidden
    // between opens, and the reset countdown is not needed then).
    onActiveChanged: {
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

            // Daily: last-7-day strip + today's count + countdown to 2am reset
            RowLayout {
                visible: root.activePage === "daily"
                spacing: Tokens.spacing.small
                Layout.alignment: Qt.AlignVCenter

                Row {
                    spacing: 3
                    Layout.alignment: Qt.AlignVCenter

                    Repeater {
                        model: root.habitWeek

                        Rectangle {
                            required property var modelData

                            width: 8
                            height: 8
                            radius: 4
                            color: modelData.count > 0
                                ? Colours.palette.m3primary
                                : Qt.alpha(Colours.palette.m3outlineVariant, 0.5)
                            opacity: modelData.isToday ? 1 : 0.75
                            border.width: modelData.isToday ? 1.5 : 0
                            border.color: Colours.palette.m3primary

                            HoverHandler {
                                id: dayHover
                            }

                            // Tooltip with date + done/total for the day.
                            Rectangle {
                                visible: dayHover.hovered
                                anchors.bottom: parent.top
                                anchors.bottomMargin: 6
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: dayTip.implicitWidth + 12
                                height: dayTip.implicitHeight + 6
                                radius: Tokens.rounding.small
                                color: Colours.palette.m3surfaceContainerHighest
                                border.width: 1
                                border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
                                z: 10

                                StyledText {
                                    id: dayTip
                                    anchors.centerIn: parent
                                    text: `${modelData.label} · ${modelData.count}/${modelData.total}`
                                    font: Tokens.font.label.small
                                    color: Colours.palette.m3onSurface
                                }
                            }
                        }
                    }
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
