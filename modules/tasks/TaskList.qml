pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.components.controls
import qs.components.containers
import qs.services
import qs.utils

FocusScope {
    id: list

    property string dataType: "tasks"
    readonly property bool isHabitList: list.dataType === "habits"
    readonly property var listModel: TaskStore.forType(list.dataType)

    property string statusFilter: "all"
    property string searchQuery: ""
    property string categoryFilter: "all"
    property string _searchDebounced: ""
    // True once the C++ TaskStore singleton has handed us its model.
    property bool _modelReady: false

    readonly property string emptyStateText: list.isHabitList ? Tr.tr("No habits yet") : Tr.tr("No tasks yet")

    readonly property real listMinHeight: 440
    readonly property real listMaxHeight: 640

    implicitHeight: CUtils.clamp(scroller.contentHeight, listMinHeight, listMaxHeight)

    readonly property bool loaded: list.listModel ? list.listModel.loaded : false
    readonly property int totalCount: list.listModel ? list.listModel.totalCount : 0
    readonly property int activeCount: list.listModel ? list.listModel.activeCount : 0
    readonly property int doneCount: list.listModel ? list.listModel.doneCount : 0
    readonly property int visibleTaskCount: list.listModel ? list.listModel.count : 0

    readonly property var categoryOptions: {
        var opts = [{ text: Tr.tr("All"), value: "all" }]
        const cats = list.listModel ? list.listModel.categories : []
        for (var i = 0; i < cats.length; i++)
            opts.push({ text: cats[i], value: cats[i] })
        return opts
    }

    // Keep the C++ store's filter state in sync with the QML controls.
    function _syncModelState() {
        list._modelReady = list.listModel !== null && list.listModel !== undefined
        if (!list._modelReady)
            return
        list.listModel.statusFilter = list.statusFilter
        list.listModel.categoryFilter = list.categoryFilter
        list.listModel.searchQuery = list._searchDebounced
        list.listModel.paused = list.editingTaskId !== "" || list.editingSubId !== ""
        list.rebuildNavCounts()
    }
    onListModelChanged: _syncModelState()
    Component.onCompleted: _syncModelState()

    function _syncPaused() {
        if (list._modelReady)
            list.listModel.paused = list.editingTaskId !== "" || list.editingSubId !== ""
    }
    onEditingTaskIdChanged: _syncPaused()
    onEditingSubIdChanged: _syncPaused()

    Timer {
        id: searchDebounce
        interval: 80
        onTriggered: {
            list._searchDebounced = list.searchQuery
            if (list._modelReady)
                list.listModel.searchQuery = list._searchDebounced
            list._afterFilterChanged()
        }
    }

    onSearchQueryChanged: searchDebounce.restart()
    onStatusFilterChanged: {
        if (list._modelReady)
            list.listModel.statusFilter = list.statusFilter
        list._afterFilterChanged()
    }
    onCategoryFilterChanged: {
        if (list._modelReady)
            list.listModel.categoryFilter = list.categoryFilter
        list._afterFilterChanged()
    }

    function _afterFilterChanged() {
        Qt.callLater(() => {
            list.rebuildNavCounts()
            list.ensureSelectionVisible()
            navController.selectTask(list.firstVisibleIndex())
        })
    }

    Connections {
        target: list._modelReady ? list.listModel : null
        function onTasksChanged() {
            list.rebuildNavCounts()
        }
        function onFilteredChanged() {
            list.rebuildNavCounts()
        }
        function onLoadedChanged() {
            list.rebuildNavCounts()
        }
        function onCategoryFilterChanged() {
            if (list.listModel && list.categoryFilter !== list.listModel.categoryFilter)
                list.categoryFilter = list.listModel.categoryFilter
        }
        function onErrorOccurred(title, detail, severity) {
            Toaster.toast(title, detail, severity === "warning" ? "warning" : "error")
        }
    }

    function isTaskVisible(index) {
        return index >= 0 && index < list.visibleTaskCount
    }

    function firstVisibleIndex() {
        return list.visibleTaskCount > 0 ? 0 : -1
    }

    function ensureSelectionVisible() {
        if (list.visibleTaskCount === 0) {
            navController.selectTask(-1)
            return
        }
        navController.clampToStructure()
    }

    property string editingTaskId: ""
    property string editingSubId: ""
    // Set when a rename commit returns focus to the list: the Enter key
    // that triggered the commit must not then toggle the task.
    property bool renameJustCommitted: false

    Timer {
        id: renameCommitGuard
        interval: 0
        onTriggered: list.renameJustCommitted = false
    }
    focus: true

    // ── Keyboard cursor + expansion: owned by TaskNavigationController (C++) ──
    // Scope triple: (listIndex, subIdx, nestedIdx), -1 = header.
    // QML feeds a structure snapshot (sizes + visibility only) and forwards
    // mutation intents; the controller is the single source of truth.
    TaskNavigationController {
        id: navController
        structure: list.navRows

        onToggleTaskRequested: li => {
            const id = list.todoIdAt(li)
            if (id)
                list.listModel.toggleTask(id)
        }
        onToggleSubtaskRequested: (li, si) => {
            const id = list.todoIdAt(li)
            const sid = list.listModel.subIdAt(li, si)
            if (id && sid)
                list.listModel.toggleSubtask(id, sid)
        }
        onToggleNestedRequested: (li, si, ni) => {
            const id = list.todoIdAt(li)
            const sid = list.listModel.subIdAt(li, si)
            const nid = list.listModel.nestedIdAt(li, si, ni)
            if (id && sid && nid)
                list.listModel.toggleNestedSubtask(id, sid, nid)
        }
        onEditTaskRequested: li => {
            list.editingSubId = ""
            list.editingTaskId = list.todoIdAt(li)
        }
        onEditSubtaskRequested: (li, si) => {
            list.editingTaskId = ""
            list.editingSubId = `${list.todoIdAt(li)}__${list.listModel.subIdAt(li, si)}`
        }
        onEditNestedRequested: (li, si, ni) => {
            list.editingTaskId = ""
            list.editingSubId = list.listModel.nestedIdAt(li, si, ni)
        }
        onScrollToIndex: li => list.keepSelectedVisible(scroller.itemAtIndex(li))
        onFocusListRequested: list.forceActiveFocus()
    }

    // Per visible task: { todoId, visible, nSub, nestedCounts: [int…] }.
    // Sizes only — the controller traverses this instead of delegates, so
    // navigation works while cards are virtualized away.
    property var navRows: []
    function rebuildNavCounts() {
        var arr = []
        var n = list.visibleTaskCount
        for (var i = 0; i < n; i++) {
            var task = list.listModel.at(i)
            if (!task)
                continue
            var nested = []
            var subIds = []
            for (var j = 0; j < task.subCount; j++) {
                const sub = task.subtaskAt(j)
                nested.push(sub ? sub.childCount : 0)
                subIds.push(sub ? sub.id : "")
            }
            arr.push({
                todoId: task.todoId,
                visible: true,
                nSub: task.subCount,
                nestedCounts: nested,
                subIds: subIds
            })
        }
        list.navRows = arr
    }

    // listIndex → data-layer resolvers (controller speaks list indices only)
    function todoIdAt(listIndex) {
        return list.listModel ? list.listModel.todoIdAt(listIndex) : ""
    }
    function subIdAt(listIndex, subIdx) {
        return list.listModel ? list.listModel.subIdAt(listIndex, subIdx) : ""
    }
    function nestedIdAt(listIndex, subIdx, nestedIdx) {
        return list.listModel ? list.listModel.nestedIdAt(listIndex, subIdx, nestedIdx) : ""
    }

    function restoreKeyboardFocus() {
        Qt.callLater(function() {
            if (!list.visible)
                return;
            if (Window.activeFocusItem)
                Window.activeFocusItem.focus = false;
            list.focus = true;
            list.forceActiveFocus(Qt.TabFocusReason);
        });
    }

    function selectTask(index) {
        navController.selectTask(index);
    }

    function keepSelectedVisible(card) {
        if (card) {
            if (card.y < scroller.contentY)
                scroller.contentY = card.y;
            else if (card.y + card.height > scroller.contentY + scroller.height)
                scroller.contentY = card.y + card.height - scroller.height;
            return;
        }
        // Virtualized case: delegate not instantiated (offscreen) — ask ListView to bring it into view
        if (navController.selectedIndex >= 0 && scroller.positionViewAtIndex) {
            scroller.positionViewAtIndex(navController.selectedIndex, ListView.Contain);
        }
    }

    Keys.onPressed: event => {
        if (list.editingTaskId !== "" || list.editingSubId !== "") {
            event.accepted = false;
            return;
        }

        // Swallow the Enter that triggered a rename commit so it
        // doesn't also toggle the just-edited item.
        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && list.renameJustCommitted) {
            list.renameJustCommitted = false
            event.accepted = true
            return
        }

        // Space activates the same selected task/subtask as Enter. Text
        // editors retain their normal space input; holding it toggles once.
        if (event.key === Qt.Key_Space && event.modifiers === Qt.NoModifier) {
            if (!event.isAutoRepeat)
                navController.handleKey(Qt.Key_Return, Qt.NoModifier)
            event.accepted = true
            return
        }

        // Alt+Up / Alt+Down: move the selected task up or down in the list.
        if ((event.key === Qt.Key_Up || event.key === Qt.Key_Down) && (event.modifiers & Qt.AltModifier)) {
            const li = navController.selectedIndex;
            const dir = event.key === Qt.Key_Up ? -1 : 1;
            const target = li + dir;
            if (li >= 0 && target >= 0 && target < list.visibleTaskCount) {
                const a = list.todoIdAt(li);
                const b = list.todoIdAt(target);
                if (a && b) {
                    list.listModel.moveTask(a, b);
                    Qt.callLater(() => {
                        const idx = list.listModel.indexOfTodoId(a);
                        if (idx >= 0) {
                            navController.selectTask(idx);
                            list.keepSelectedVisible(scroller.itemAtIndex(idx));
                        }
                    });
                }
            }
            event.accepted = true;
            return;
        }

        if (navController.handleKey(event.key, event.modifiers))
            event.accepted = true
    }

    // ── Virtualized ListView — only visible delegates instantiated ──
    ListView {
        id: scroller
        anchors.fill: parent
        clip: true
        model: list.listModel
        spacing: Tokens.spacing.small
        cacheBuffer: 300
        reuseItems: true
        interactive: contentHeight > height
        flickableDirection: Flickable.VerticalFlick
        focus: false

        StyledScrollBar.vertical: StyledScrollBar {
            flickable: scroller
        }

        delegate: TaskCard {
            required property int index
            required property TaskData modelData

            width: ListView.view ? ListView.view.width : parent ? parent.width : 0
            height: implicitHeight
            visible: true

            taskData: modelData
            taskIndex: index
            isEditing: list.editingTaskId === modelData.todoId
            isSelected: navController.selectedIndex === index
            nav: navController
            nSub: modelData.subCount
            dSub: modelData.doneSubCount
            prog: modelData.progress
            isHabitList: list.isHabitList
            icon: list.isHabitList ? (modelData.icon || "") : ""
            showStreak: list.isHabitList

            editingSubId: list.editingSubId

            onSelectionRequested: function() {
                list.forceActiveFocus()
                list.selectTask(index)
            }

            onSubtaskSelectionRequested: function(subIdx) {
                list.forceActiveFocus()
                navController.selectSubtask(index, subIdx)
                list.keepSelectedVisible(scroller.itemAtIndex(index))
            }

            onAddChildCancelled: function(taskIdx, subIdx) {
                list.forceActiveFocus()
                navController.selectSubtask(index, subIdx)
                list.keepSelectedVisible(scroller.itemAtIndex(index))
            }

            onToggleRequested: function(taskIdx) {
                const id = list.todoIdAt(taskIdx)
                if (id) list.listModel.toggleTask(id)
            }
            onRenameRequested: function(taskIdx, newTitle) {
                const id = list.todoIdAt(taskIdx)
                if (id) list.listModel.renameTask(id, newTitle)
                list.editingTaskId = ""
                list.renameJustCommitted = true
                renameCommitGuard.restart()
                list.restoreKeyboardFocus()
            }
            onDeleteRequested: function(taskIdx) {
                const id = list.todoIdAt(taskIdx)
                if (id) list.listModel.deleteTask(id)
            }
            onAddSubtaskRequested: function(taskIdx, title) {
                const id = list.todoIdAt(taskIdx)
                if (id) list.listModel.addSubtask(id, title)
            }
            onToggleSubtaskRequested: function(taskIdx, subIdx) {
                const id = list.todoIdAt(taskIdx)
                const sid = list.subIdAt(taskIdx, subIdx)
                if (id && sid) list.listModel.toggleSubtask(id, sid)
            }
            onDeleteSubtaskRequested: function(taskIdx, subIdx) {
                const id = list.todoIdAt(taskIdx)
                const sid = list.subIdAt(taskIdx, subIdx)
                if (id && sid) list.listModel.deleteSubtask(id, sid)
            }
            onRenameSubtaskRequested: function(taskIdx, subIdx, newTitle) {
                const id = list.todoIdAt(taskIdx)
                const sid = list.subIdAt(taskIdx, subIdx)
                if (id && sid) list.listModel.renameSubtask(id, sid, newTitle)
                list.editingSubId = ""
                list.renameJustCommitted = true
                renameCommitGuard.restart()
                list.restoreKeyboardFocus()
            }
            onAddNestedSubtaskRequested: function(taskIdx, subIdx, title) {
                const id = list.todoIdAt(taskIdx)
                const sid = list.subIdAt(taskIdx, subIdx)
                if (id && sid) list.listModel.addNestedSubtask(id, sid, title)
            }
            onToggleNestedSubtaskRequested: function(taskIdx, subIdx, nestedIdx) {
                const id = list.todoIdAt(taskIdx)
                const sid = list.subIdAt(taskIdx, subIdx)
                const nid = list.nestedIdAt(taskIdx, subIdx, nestedIdx)
                if (id && sid && nid) list.listModel.toggleNestedSubtask(id, sid, nid)
            }
            onDeleteNestedSubtaskRequested: function(taskIdx, subIdx, nestedIdx) {
                const id = list.todoIdAt(taskIdx)
                const sid = list.subIdAt(taskIdx, subIdx)
                const nid = list.nestedIdAt(taskIdx, subIdx, nestedIdx)
                if (id && sid && nid) list.listModel.deleteNestedSubtask(id, sid, nid)
            }
            onRenameNestedSubtaskRequested: function(taskIdx, subIdx, nestedIdx, newTitle) {
                const id = list.todoIdAt(taskIdx)
                const sid = list.subIdAt(taskIdx, subIdx)
                const nid = list.nestedIdAt(taskIdx, subIdx, nestedIdx)
                if (id && sid && nid) list.listModel.renameNestedSubtask(id, sid, nid, newTitle)
                list.editingSubId = ""
                list.renameJustCommitted = true
                renameCommitGuard.restart()
                list.restoreKeyboardFocus()
            }
            onEditingStarted: function(taskId) {
                list.editingSubId = ""
                list.editingTaskId = taskId
            }
            onEditingCancelled: function() {
                list.editingTaskId = ""
                list.restoreKeyboardFocus()
            }
            onSubtaskEditingStarted: function(subtaskId) {
                list.editingTaskId = ""
                list.editingSubId = subtaskId
            }
            onSubtaskEditingCancelled: function() {
                list.editingSubId = ""
                list.restoreKeyboardFocus()
            }
        }

        footer: Item {
            width: 1
            height: Tokens.padding.medium
        }
    }

    // Empty state overlay (visible when no tasks match filter/search, not part of ListView model)
    Item {
        anchors.fill: parent
        visible: list.loaded && list.visibleTaskCount === 0
        ColumnLayout {
            id: emptyState
            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: list.searchQuery.trim().length > 0 ? "search_off"
                    : list.statusFilter === "done" ? "sentiment_satisfied" : "check_circle"
                fontStyle: Tokens.font.icon.builders.extraLarge.build()
                color: Colours.palette.m3outlineVariant
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: {
                    if (list.searchQuery.trim().length > 0) {
                        return Tr.tr('No matches for "%1"').arg(list.searchQuery.trim())
                    }
                    if (list.statusFilter === "done") return Tr.tr("Nothing completed yet")
                    if (list.statusFilter === "active") return Tr.tr("All caught up!")
                    return list.emptyStateText
                }
                color: Colours.palette.m3outlineVariant
                elide: Text.ElideRight
                Layout.maximumWidth: list.width - Tokens.padding.extraLarge * 2
            }
        }
    }

    function addTask(title, icon, type) {
        if (!list.listModel)
            return;
        list.listModel.addTask(title, list.isHabitList ? (icon || "") : "", type || "");
    }
}
