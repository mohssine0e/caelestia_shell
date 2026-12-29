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
            root.activePage = root.activePage === "tasks" ? "daily" : "tasks"
            root.focusActiveList()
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
        onPressed: root.focusActiveList()
    }

    // When embedded as a dashboard tab, only take keyboard focus while the tab
    // is actually the active one, so switching tabs does not steal keys.
    onActiveChanged: {
        if (active)
            Qt.callLater(() => root.focusActiveList())
    }

    // Only the active page's list is instantiated; the other one is released.
    function activeList() {
        return root.activePage === "tasks" ? taskListLoader.item : habitListLoader.item
    }

    function focusActiveList() {
        const l = root.activeList()
        if (l)
            l.forceActiveFocus()
    }

    property string activePage: "tasks"
    property string statusFilter: "all"
    property string habitType: "build"
    property string habitIcon: "task_alt"

    // True while the popout is actually open (set by Wrapper).
    property bool active: false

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
            statusFilter: root.statusFilter

            onHabitTypeSelected: type => root.habitType = type
            onHabitIconSelected: icon => root.habitIcon = icon
            onPageChanged: page => root.activePage = page
            onStatusFilterSelected: value => root.statusFilter = value

            onEscapePressed: root.focusActiveList()

            onCaptureAccepted: text => {
                const l = root.activeList()
                if (!l)
                    return
                if (root.activePage === "daily")
                    l.addTask(text, root.habitIcon, root.habitType)
                else
                    l.addTask(text)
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

        // ── Task list (lazy: only the active page is instantiated) ──
        Loader {
            id: taskListLoader
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: root.activePage === "tasks"
            visible: active
            onLoaded: if (root.active) Qt.callLater(() => root.focusActiveList())
            sourceComponent: Component {
                TaskList {
                    dataType: "tasks"
                    statusFilter: root.statusFilter
                }
            }
        }

        // ── Habit list ───────────────────────────────────────────
        Loader {
            id: habitListLoader
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: root.activePage === "daily"
            visible: active
            onLoaded: if (root.active) Qt.callLater(() => root.focusActiveList())
            sourceComponent: Component {
                TaskList {
                    dataType: "habits"
                    statusFilter: root.statusFilter
                }
            }
        }

        }

}
