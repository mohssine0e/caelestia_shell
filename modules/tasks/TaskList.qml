pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QC
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.containers
import qs.services
import qs.utils

FocusScope {
    id: list

    property string dataType: "tasks"
    readonly property bool isHabitList: list.dataType === "habits"

    property string statusFilter: "all"
    property string searchQuery: ""
    property string categoryFilter: "all"

    readonly property string dataPath: `${Paths.data}/tasks/${list.dataType}.json`
    readonly property string legacyPath: `${Paths.home}/${list.dataType}.json`
    property bool pathReady: false
    property string _lastLoadedText: ""
    
    readonly property string emptyStateText: list.dataType === "habits" ? Tr.tr("No habits yet") : Tr.tr("No tasks yet")
    
    readonly property real listMinHeight: 440
    readonly property real listMaxHeight: 640

    implicitHeight: CUtils.clamp(scroller.contentHeight, listMinHeight, listMaxHeight)

    property var tasks: []
    property bool loaded: false
    property bool tasksLoaded: false
    property var taskMap: ({})
    property var taskIndexMap: ({})

    // ── Derived-data caches ─────────────────────────────────────
    // Plain JS objects that are MUTATED IN PLACE and never re-assigned
    // (except resetCaches on load). The old copy-on-write caches
    // re-assigned the property from inside delegate bindings, which
    // re-triggered every delegate's binding on each cache miss (and
    // copied the whole cache each time).
    // Entries are validated by task identity (entry.task === current task
    // object), so nothing needs manual invalidation: a changed task simply
    // misses and is recomputed.
    property var _progressCache: ({})
    property var _durationCache: ({})
    property var _searchCache: ({})
    readonly property var _emptyProgress: ({ total: 0, done: 0, ratio: 0 })

    function resetCaches() {
        _progressCache = ({})
        _durationCache = ({})
        _searchCache = ({})
    }

    function getProgressData(todoId) {
        var task = taskMap[todoId]
        if (!task) return _emptyProgress
        var cached = _progressCache[todoId]
        if (cached && cached.task === task) return cached.value
        var subs = task.subtasks || []
        var total = subs.length
        var res
        if (total === 0) {
            res = { total: 0, done: 0, ratio: task.done ? 1 : 0 }
        } else {
            var done = 0
            for (var i = 0; i < total; i++) if (subs[i].done) done++
            res = { total: total, done: done, ratio: done / total }
        }
        _progressCache[todoId] = { task: task, value: res }
        return res
    }

    function getTaskDuration(todoId) {
        var task = taskMap[todoId]
        if (!task) return 0
        var cached = _durationCache[todoId]
        if (cached && cached.task === task) return cached.value
        var subs = task.subtasks || []
        var val = 0
        if (subs.length > 0) {
            for (var i = 0; i < subs.length; i++) val += (subs[i].minutes || 0)
        } else {
            val = task.minutes || 0
        }
        _durationCache[todoId] = { task: task, value: val }
        return val
    }

        function getSubtaskDuration(todoId, subIdx) {
        var task = taskMap[todoId]
        if (!task) return 0
        var sub = (task.subtasks || [])[subIdx]
        if (!sub) return 0

        var kids = sub.children || []
        if (kids.length > 0) {
            var val = 0
            for (var i = 0; i < kids.length; i++) val += (kids[i].minutes || 0)
            return val
        }
        return sub.minutes || 0
    }

    

    // One lower-cased haystack per task (title + subtask titles) so a search
    // is a single indexOf per task instead of toLowerCase() on every subtask.
    function getSearchText(todoId, task) {
        var cached = _searchCache[todoId]
        if (cached && cached.task === task) return cached.text
        var parts = [task.title || ""]
        var subs = task.subtasks || []
        for (var i = 0; i < subs.length; i++) {
            parts.push(subs[i].title || "")
            var kids = subs[i].children || []
            for (var k = 0; k < kids.length; k++) parts.push(kids[k].title || "")
        }
        var text = parts.join("\n").toLowerCase()
        _searchCache[todoId] = { task: task, text: text }
        return text
    }

    readonly property string searchLower: searchQuery.trim().toLowerCase()

    // "all" plus every distinct category in the list, sorted. Re-evaluated
    // whenever the task array is reassigned (add/rename/toggle), so a newly
    // created category appears immediately and a renamed-away one drops out.
    readonly property var categoryOptions: {
        var opts = [{ text: Tr.tr("All"), value: "all" }]
        var seen = {}
        for (var i = 0; i < list.tasks.length; i++) {
            var c = (list.tasks[i].category || "").trim()
            if (c && !seen[c]) {
                seen[c] = true
                opts.push({ text: c, value: c })
            }
        }
        opts.sort(function(a, b) {
            return a.value < b.value ? -1 : a.value > b.value ? 1 : 0
        })
        return opts
    }

    // THE filter (status + search). Used by the delegates' `visible`,
    // isTaskVisible() and visibleTaskCount, so the rules live in one place.
    function matchesFilter(task, todoId) {
        if (!task) return false
        var status = list.statusFilter
        if (status === "active" && task.done) return false
        if (status === "done" && !task.done) return false
        var cat = list.categoryFilter.toLowerCase()
        if (cat !== "all" && (task.category || "").toLowerCase() !== cat)
            return false
        var q = list.searchLower
        if (q && getSearchText(todoId, task).indexOf(q) === -1) return false
        return true
    }

    // ── Data Layer (DataManager bridge) ──
    DataManager {
        id: dataManager
        tasks: list.tasks
        habitMode: list.isHabitList

        onTaskAdded: (taskId, task) => {
            filteredModel.insert(0, { todoId: taskId });
            list.tasks = dataManager.tasks;
            list.updateMaps();
            list.refresh();
        }

        onTaskDeleted: (taskId) => {
            for (var i = 0; i < filteredModel.count; i++) {
                if (filteredModel.get(i).todoId === taskId) {
                    filteredModel.remove(i);
                    break;
                }
            }
            list.tasks = dataManager.tasks;
            list.updateMaps();
            list.refresh(); // rebuilds structure → controller clamps the cursor
        }

        onTaskToggled: (taskId, newState) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.updateFilteredModel()
            list.rebuildNavCounts()
            list.requestSave()
        }

        onTaskPinned: (taskId, pinned) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.updateFilteredModel()
            list.rebuildNavCounts()
            list.requestSave()
        }

        onTaskMoved: (taskId, fromIndex, toIndex) => {
            list.tasks = dataManager.tasks
            list.updateMaps()
            list.updateFilteredModel()
            list.rebuildNavCounts()
            list.requestSave()
            // Keep the cursor on the moved task at its new list position.
            for (var i = 0; i < filteredModel.count; i++) {
                if (filteredModel.get(i).todoId === taskId) {
                    navController.selectTask(i)
                    list.keepSelectedVisible(scroller.itemAtIndex(i))
                    break
                }
            }
        }

        onTaskRenamed: (taskId, oldTitle, newTitle) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.updateFilteredModel()
            list.rebuildNavCounts()
            list.editingTaskId = ""
            list.renameJustCommitted = true
            renameCommitGuard.restart()
            list.restoreKeyboardFocus()
            list.requestSave()
        }

        onSubtaskAdded: (taskId, subtaskId) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.rebuildNavCounts()
            list.requestSave()
        }

        onSubtaskToggled: (taskId, subtaskId, newState) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.requestSave()
        }

        onSubtaskRenamed: (taskId, subtaskId, oldTitle, newTitle) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.editingSubId = ""
            list.renameJustCommitted = true
            renameCommitGuard.restart()
            list.restoreKeyboardFocus()
            list.requestSave()
        }

        onSubtaskDeleted: (taskId, subtaskId) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.rebuildNavCounts() // controller clamps the cursor to the new counts
            list.requestSave()
        }

        onNestedSubtaskAdded: (taskId, subtaskId, nestedId) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.rebuildNavCounts()
            list.requestSave()
        }

        onNestedSubtaskToggled: (taskId, subtaskId, nestedId, newState) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.rebuildNavCounts()
            list.requestSave()
        }

        onNestedSubtaskRenamed: (taskId, subtaskId, nestedId, oldTitle, newTitle) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.editingSubId = ""
            list.renameJustCommitted = true
            renameCommitGuard.restart()
            list.restoreKeyboardFocus()
            list.rebuildNavCounts()
            list.requestSave()
        }

        onNestedSubtaskDeleted: (taskId, subtaskId, nestedId) => {
            list.tasks = dataManager.tasks
            list.updateMapsForTask(taskId)
            list.rebuildNavCounts() // controller clamps the nested cursor
            list.requestSave()
        }

        onHabitDayRolledOver: () => {
            list.tasks = dataManager.tasks;
            list.updateMaps();
            list.refresh();
        }
    }

    // ── 2am habit-day rollover ── (P-C1: single-shot to next reset, lighter idle CPU)
    Timer {
        id: habitResetTimer
        running: list.isHabitList && list.loaded
        repeat: true
        interval: 60000
        triggeredOnStart: true
        onTriggered: {
            var changed = dataManager.applyHabitDayRollover()
            var ms = dataManager.msUntilNextReset()
            // Sleep until next 2am (not every 60s) — only wake once per day when idle
            interval = Math.max(1000, ms + 250)
            // If nothing changed and not habits, we could stop, but keep running for day change
            if (!changed && !list.isHabitList) interval = 60000
        }
    }

    Timer {
        id: saveTimer
        interval: 400 // coalesced: rapid toggles (5 subs) → 1 stringify, lighter CPU (P-A4)
        onTriggered: list.save()
    }

    // Debounce search so typing "lab" doesn't move the selection 3× in quick succession (P-A5)
    Timer {
        id: searchDebounce
        interval: 80
        onTriggered: {
            list.updateFilteredModel()
            list.ensureSelectionVisible()
            navController.selectTask(list.firstVisibleIndex())
            list.rebuildNavCounts()
        }
    }

    ListModel {
        id: filteredModel
    }

    // ── Controller (filtering, selection, navigation) ──
    function updateMaps() {
        taskMap = dataManager.getTaskMap();
        taskIndexMap = dataManager.getTaskIndexMap();
    }
    // Incremental: swap in only one task (no per-cache invalidation needed —
    // the caches validate by task identity).
    function updateMapsForTask(taskId) {
        var fresh = dataManager.getTaskMap()[taskId]
        var next = Object.assign({}, taskMap)
        if (fresh) next[taskId] = fresh
        else delete next[taskId]   // deleted — index map is rebuilt by the full updateMaps() path
        taskMap = next
    }

    function updateFilteredModel() {
        var pinnedActiveIds = [];
        var unpinnedActiveIds = [];
        var pinnedDoneIds = [];
        var unpinnedDoneIds = [];

        var allIds = dataManager.getFilteredTasks("", "");
        for (var i = 0; i < allIds.length; i++) {
            var tid = allIds[i];
            var task = list.taskMap[tid];
            if (list.matchesFilter(task, tid)) {
                if (task && task.pinned) {
                    if (task.done) {
                        pinnedDoneIds.push(tid);
                    } else {
                        pinnedActiveIds.push(tid);
                    }
                } else {
                    if (task && task.done) {
                        unpinnedDoneIds.push(tid);
                    } else {
                        unpinnedActiveIds.push(tid);
                    }
                }
            }
        }
        var filteredIds = pinnedActiveIds.concat(unpinnedActiveIds, pinnedDoneIds, unpinnedDoneIds);

        // Fast-path: check if model already matches target exactly
        var targetCount = filteredIds.length;
        if (filteredModel.count === targetCount) {
            var same = true;
            for (var j = 0; j < targetCount; j++) {
                if (filteredModel.get(j).todoId !== filteredIds[j]) {
                    same = false;
                    break;
                }
            }
            if (same) return;
        }

        // Lightweight In-Place Reconciliation (re-uses delegates, 0 flicker, 0 full rebuilds)
        var targetSet = {};
        for (var t = 0; t < targetCount; t++) {
            targetSet[filteredIds[t]] = true;
        }
        // 1. Remove obsolete items in reverse
        for (var r = filteredModel.count - 1; r >= 0; r--) {
            if (!targetSet[filteredModel.get(r).todoId]) {
                filteredModel.remove(r);
            }
        }

        // 2. In-place reorder & insert
        for (var k = 0; k < targetCount; k++) {
            var targetId = filteredIds[k];
            if (k < filteredModel.count) {
                var currentId = filteredModel.get(k).todoId;
                if (currentId === targetId) continue;

                var foundIdx = -1;
                for (var m = k + 1; m < filteredModel.count; m++) {
                    if (filteredModel.get(m).todoId === targetId) {
                        foundIdx = m;
                        break;
                    }
                }
                if (foundIdx !== -1) {
                    filteredModel.move(foundIdx, k, 1);
                } else {
                    filteredModel.insert(k, { todoId: targetId });
                }
            } else {
                filteredModel.append({ todoId: targetId });
            }
        }

        // 3. Trim any trailing items
        while (filteredModel.count > targetCount) {
            filteredModel.remove(filteredModel.count - 1);
        }
    }

    // Mirrors the delegates' visible binding (status filter + search).
    function isTaskVisible(index) {
        return index >= 0 && index < filteredModel.count;
    }

    // Nearest visible index searching from `from` in `dir` (+1 / -1) with
    // wrap-around; -1 when nothing is visible.
    function nextVisibleIndex(from, dir) {
        var count = filteredModel.count;
        if (count === 0) return -1;
        if (from < 0) return dir > 0 ? 0 : count - 1;
        return (from + dir + count) % count;
    }

    function firstVisibleIndex() {
        return filteredModel.count > 0 ? 0 : -1;
    }

    function lastVisibleIndex() {
        return filteredModel.count > 0 ? filteredModel.count - 1 : -1;
    }

    // Keep the selection on a visible task after data changes (e.g. a task
    // toggled away under the "active" filter).
    function ensureSelectionVisible() {
        if (filteredModel.count === 0) {
            navController.selectTask(-1);
            return;
        }
        // Structure was just rebuilt; let the controller clamp the cursor
        // (visible row, sub bounds, nested bounds) in one shot.
        navController.clampToStructure();
    }

    function refresh() {
        list.tasks = dataManager.tasks;
        list.updateMaps();
        list.updateFilteredModel();
        list.ensureSelectionVisible();
        list.rebuildNavCounts();
        list.requestSave();
    }

    onTasksChanged: {
        if (dataManager.tasks !== list.tasks)
            dataManager.tasks = list.tasks;
        list.updateMaps();
        list.updateFilteredModel();
        // If the active category no longer exists (every task renamed away),
        // fall back to "all" rather than showing an empty, unfilterable view.
        if (list.categoryFilter !== "all") {
            var stillThere = false
            for (var i = 0; i < list.tasks.length; i++) {
                if ((list.tasks[i].category || "").toLowerCase() === list.categoryFilter.toLowerCase()) {
                    stillThere = true
                    break
                }
            }
            if (!stillThere)
                list.categoryFilter = "all"
        }
    }

    onLoadedChanged: {
        if (loaded) {
            dataManager.tasks = list.tasks;
            list.updateMaps();
            list.updateFilteredModel();
            list.rebuildNavCounts();
        }
    }

    onStatusFilterChanged: {
        list.updateFilteredModel();
        list.ensureSelectionVisible();
        navController.selectTask(list.firstVisibleIndex());
        list.rebuildNavCounts();
    }

    onCategoryFilterChanged: {
        list.updateFilteredModel();
        list.ensureSelectionVisible();
        navController.selectTask(list.firstVisibleIndex());
        list.rebuildNavCounts();
    }

    onSearchQueryChanged: searchDebounce.restart()

    readonly property int visibleTaskCount: filteredModel.count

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
            const ti = list.dataTaskIndex(li)
            if (ti >= 0) dataManager.toggleTask(ti)
        }
        onToggleSubtaskRequested: (li, si) => {
            const ti = list.dataTaskIndex(li)
            if (ti >= 0) dataManager.toggleSubtask(ti, si)
        }
        onToggleNestedRequested: (li, si, ni) => {
            const ti = list.dataTaskIndex(li)
            if (ti >= 0) dataManager.toggleNestedSubtask(ti, si, ni)
        }
        onEditTaskRequested: li => {
            list.editingSubId = ""
            list.editingTaskId = list.todoIdAt(li)
        }
        onEditSubtaskRequested: (li, si) => {
            list.editingTaskId = ""
            list.editingSubId = `${list.todoIdAt(li)}__${list.subIdAt(li, si)}`
        }
        onEditNestedRequested: (li, si, ni) => {
            list.editingTaskId = ""
            list.editingSubId = list.nestedIdAt(li, si, ni)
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
        var n = filteredModel.count
        for (var i = 0; i < n; i++) {
            var todoId = filteredModel.get(i).todoId
            var task = list.taskMap[todoId]
            var subs = task ? (task.subtasks || []) : []
                        var nested = []
            var subIds = []
            for (var j = 0; j < subs.length; j++) {
                nested.push((subs[j].children || []).length)
                subIds.push(subs[j].id ?? "")
            }
            arr.push({
                todoId: todoId,
                visible: true,
                nSub: subs.length,
                nestedCounts: nested,
                subIds: subIds
            })
        }
        list.navRows = arr
    }
    function navOf(listIndex) {
        return (listIndex >= 0 && listIndex < list.navRows.length) ? list.navRows[listIndex] : null
    }

    // listIndex → data-layer resolvers (controller speaks list indices only)
    function todoIdAt(listIndex) {
        if (listIndex < 0 || listIndex >= filteredModel.count) return ""
        return filteredModel.get(listIndex).todoId
    }
    function dataTaskIndex(listIndex) {
        const id = list.todoIdAt(listIndex)
        return id ? (list.taskIndexMap[id] ?? -1) : -1
    }
    function subIdAt(listIndex, subIdx) {
        const task = list.taskMap[list.todoIdAt(listIndex)]
        return task ? ((task.subtasks || [])[subIdx] || {}).id ?? "" : ""
    }
    function nestedIdAt(listIndex, subIdx, nestedIdx) {
        const task = list.taskMap[list.todoIdAt(listIndex)]
        if (!task) return ""
        const kids = ((task.subtasks || [])[subIdx] || {}).children || []
        return (kids[nestedIdx] || {}).id ?? ""
    }

    function selectedCard() {
        return navController.selectedIndex >= 0 ? scroller.itemAtIndex(navController.selectedIndex) : null;
    }

    function restoreKeyboardFocus() {
        Qt.callLater(function() {
            if (!list.visible)
                return;
            // Release focus from any lingering item first
            if (Window.activeFocusItem)
                Window.activeFocusItem.focus = false;
            list.focus = true;
            list.forceActiveFocus(Qt.TabFocusReason);
        });
    }

    function selectTask(index) {
        navController.selectTask(index);
    }

    function toggleSelected() {
        const li = navController.selectedIndex;
        const ti = list.dataTaskIndex(li);
        if (ti < 0)
            return;
        const si = navController.selectedSubtaskIndex;
        const ni = navController.selectedNestedIndex;
        if (si >= 0 && ni >= 0)
            dataManager.toggleNestedSubtask(ti, si, ni);
        else if (si >= 0)
            dataManager.toggleSubtask(ti, si);
        else
            dataManager.toggleTask(ti); // header: no subs → direct; with subs → cascade
    }

    function beginEditingSelected() {
        const li = navController.selectedIndex;
        const taskId = list.todoIdAt(li);
        if (!taskId)
            return;
        const task = list.taskMap[taskId];
        const si = navController.selectedSubtaskIndex;
        const ni = navController.selectedNestedIndex;

        if (si >= 0 && ni >= 0 && task) {
            const kids = ((task.subtasks || [])[si] || {}).children || [];
            if (ni < kids.length) {
                list.editingTaskId = "";
                list.editingSubId = kids[ni].id;
                return;
            }
        }
        if (si >= 0 && task && si < (task.subtasks || []).length) {
            list.editingTaskId = "";
            list.editingSubId = `${taskId}__${task.subtasks[si].id}`;
        } else {
            list.editingSubId = "";
            list.editingTaskId = taskId;
        }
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

    function finishLoad() {
        if (!list.tasksLoaded)
            return;

        var migrated = false;
        for (var i = 0; i < list.tasks.length; i++) {
            var task = list.tasks[i];
            // Backfill every task, not just habits: streak/completionDates
            // plus the new link/category fields. updateStreaks is habit-only.
            if (dataManager.ensureHabitFields(task))
                migrated = true;
            if (list.isHabitList)
                dataManager.updateStreaks(task);
            for (var j = 0; j < (task.subtasks || []).length; j++) {
                if (dataManager.ensureSubtaskFields(task.subtasks[j]))
                    migrated = true;
                // P-C2: avoid `delete` (de-optimizes QML/JS object shapes) — set to undefined instead
                if (task.subtasks[j].completions !== undefined) {
                    task.subtasks[j].completions = undefined;
                    migrated = true;
                }
            }
            if (!task.completionDates) {
                task.completionDates = [];
                migrated = true;
            }
            dataManager.syncDone(task);
        }

        if (list.isHabitList)
            dataManager.applyHabitDayRollover();
        list.loaded = true;
        if (migrated)
            list.requestSave();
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

        // P key to toggle pinned status of selected task
        if (event.key === Qt.Key_P && !event.modifiers) {
            if (navController.selectedIndex >= 0 && navController.selectedIndex < filteredModel.count) {
                var tid = filteredModel.get(navController.selectedIndex).todoId;
                var absIdx = list.taskIndexMap[tid];
                if (absIdx !== undefined && absIdx >= 0) {
                    dataManager.togglePin(absIdx);
                    event.accepted = true;
                    return;
                }
            }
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
            const ti = list.dataTaskIndex(li);
            const dir = event.key === Qt.Key_Up ? -1 : 1;
            const target = li + dir;
            if (ti >= 0 && target >= 0 && target < filteredModel.count) {
                const targetData = list.dataTaskIndex(target);
                if (targetData >= 0)
                    dataManager.moveTask(ti, targetData);
            }
            event.accepted = true;
            return;
        }

        if (navController.handleKey(event.key, event.modifiers))
            event.accepted = true
    }

    // ── Drag reorder ──
    property string reorderTaskId: ""
    property int reorderFromIndex: -1
    property int reorderTargetIndex: -1

    function beginReorder(taskId, sceneY) {
        var from = -1;
        for (var i = 0; i < filteredModel.count; i++) {
            if (filteredModel.get(i).todoId === taskId) {
                from = i;
                break;
            }
        }
        list.reorderTaskId = taskId;
        list.reorderFromIndex = from;
        list.reorderTargetIndex = from;
        list.updateReorder(sceneY);
    }

    function updateReorder(sceneY) {
        if (list.reorderFromIndex < 0)
            return;
        var y = scroller.mapFromItem(null, 0, sceneY).y;
        var target = 0;
        for (var i = 0; i < filteredModel.count; i++) {
            var item = scroller.itemAtIndex(i);
            if (!item)
                continue;
            var top = item.mapToItem(scroller, 0, 0).y;
            if (y >= top)
                target = i;
            else
                break;
        }
        list.reorderTargetIndex = target;
    }

    function endReorder() {
        if (list.reorderFromIndex >= 0 && list.reorderTargetIndex >= 0
                && list.reorderTargetIndex !== list.reorderFromIndex) {
            var fromData = list.dataTaskIndex(list.reorderFromIndex);
            var toData = list.dataTaskIndex(list.reorderTargetIndex);
            if (fromData >= 0 && toData >= 0)
                dataManager.moveTask(fromData, toData);
        }
        list.reorderTaskId = "";
        list.reorderFromIndex = -1;
        list.reorderTargetIndex = -1;
    }

    // ── Persistence (load/save) ──
    StoreRecovery {
        id: storageRecovery
        storePath: list.dataPath
        onBackedUp: {
            Toaster.toast(Tr.tr("Tasks file was unreadable"), Tr.tr("A copy is saved at %1").arg(storageRecovery.backupPath), "warning")
            list.save()
        }
        onBackupFailed: Toaster.toast(Tr.tr("Tasks file is unreadable"), Tr.tr("Could not back it up. Changes are paused."), "error")
    }

    Process {
        id: migrateProc
        command: ["python3", Quickshell.shellPath("scripts/tasks_migrate.py"), list.dataPath, list.legacyPath]
        onExited: code => {
            if (code !== 0) console.warn("[Tasks] migrate failed:", code)
            list.pathReady = true
        }
    }

    Component.onCompleted: migrateProc.running = true

    FileView {
        id: storage
        path: list.pathReady ? list.dataPath : ""
        watchChanges: true
        onFileChanged: {
            if (list.editingTaskId === "" && list.editingSubId === "" && !saveTimer.running)
                storage.reload()
        }
        onLoaded: {
            if (text() === list._lastLoadedText && list.tasksLoaded)
                return;
            list._lastLoadedText = text();
            try {
                var raw = JSON.parse(text());
                var parsed = Array.isArray(raw) ? raw : (raw.habits || []);
                for (var i = 0; i < parsed.length; i++) {
                    var t = parsed[i];
                    if (!t.subtasks) t.subtasks = [];
                    for (var j = 0; j < t.subtasks.length; j++) {
                        if (!t.subtasks[j].id)
                            t.subtasks[j].id = String(Date.now() + "-" + j);
                    }
                    if (!t.todoId) t.todoId = String(t.id || Date.now() + "-" + i);
                    t.todoId = String(t.todoId);
                    if (t.pinned === undefined) t.pinned = false;
                }
                list.resetCaches();
                list.tasks = parsed;
                list.tasksLoaded = true;
                list.finishLoad();
            } catch (e) {
                list.resetCaches();
                list.tasks = [];
                list.tasksLoaded = true;
                storageRecovery.markCorrupt();
                list.finishLoad();
            }
        }
        onLoadFailed: function(err) {
            list.resetCaches();
            list.tasks = [];
            list.tasksLoaded = true;
            if (err === FileViewError.FileNotFound)
                Qt.callLater(function() { storage.setText("[]"); });
            else
                storageRecovery.markCorrupt();
            list.finishLoad();
        }
    }

    function save() {
        if (!storageRecovery.writesAllowed) return;
        const json = JSON.stringify(list.tasks, null, 2);
        list._lastLoadedText = json;
        storage.setText(json);
    }

    function requestSave() {
        saveTimer.restart();
    }

    // ── View (repeater, delegates, empty state) ──
    readonly property int activeCount: {
        var count = 0;
        for (var i = 0; i < list.tasks.length; i++) {
            if (!list.tasks[i].done) count++;
        }
        return count;
    }
    readonly property int doneCount: Math.max(0, list.tasks.length - activeCount)
    readonly property string habitDay: dataManager.currentHabitDay

    // ── Optimized View: virtualized ListView (P-A1) — only visible delegates instantiated
    // Replaces StyledFlickable+ColumnLayout+Repeater (which created all delegates) with
    // ListView reuseItems. Keeps emptyState as overlay, not as delegate, so hidden filtered
    // tasks don't reserve space. cacheBuffer trades scroll smoothness for fewer live cards.
    ListView {
        id: scroller
        anchors.fill: parent
        clip: true
        model: filteredModel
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
            required property string todoId
            required property int index

            width: ListView.view ? ListView.view.width : parent ? parent.width : 0
            height: implicitHeight
            visible: true

            property var taskMap: list.taskMap
            property var taskIndexMap: list.taskIndexMap

            readonly property var task: (function() {
                var t = taskMap[todoId]
                if (t) return t
                return {
                    todoId: todoId,
                    icon: null,
                    title: "",
                    done: false,
                    subtasks: [],
                    streak: 0,
                    bestStreak: 0
                }
            })()

            readonly property int absIdx: (function() {
                var idx = taskIndexMap[todoId]
                return idx !== undefined ? idx : -1
            })()

            // Memoized per task (identity-validated, mutated in place)
            readonly property var progressData: {
                const _t = taskMap[todoId]
                return _t ? list.getProgressData(todoId) : list._emptyProgress
            }

            taskData: task
            taskIndex: absIdx
                        isEditing: list.editingTaskId === task.todoId
            isSelected: navController.selectedIndex === index
            // Cursor lives on TaskNavigationController (nav). Passing it so
            // TaskCard computes selectedSubtaskIndex/selectedNestedIndex via
            // its own readonly accessors (root.nav.selected*), not via external
            // binding assignment (which readonly props reject).
            nav: navController
            nSub: progressData.total
            dSub: progressData.done
            prog: progressData.ratio
            taskDuration: {
                const _t =taskMap[todoId]
                return _t ? list.getTaskDuration(todoId) : 0
            }
            isHabitList: list.isHabitList
            icon: list.isHabitList ? (task.icon || "") : ""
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
                // Esc from the add-nested field: hand focus back to the list
                // and land the cursor on the parent subtask row so arrows
                // keep working immediately.
                list.forceActiveFocus()
                navController.selectSubtask(index, subIdx)
                list.keepSelectedVisible(scroller.itemAtIndex(index))
            }

            onToggleRequested: function(taskIdx) { dataManager.toggleTask(taskIdx) }
            onRenameRequested: function(taskIdx, newTitle) { dataManager.renameTask(taskIdx, newTitle) }
            onDeleteRequested: function(taskIdx) { dataManager.deleteTask(taskIdx) }
            onReorderStarted: function(sceneY) { list.beginReorder(todoId, sceneY) }
            onReorderMoved: function(sceneY) { list.updateReorder(sceneY) }
            onReorderFinished: list.endReorder()
            onAddSubtaskRequested: function(taskIdx, title) { dataManager.addSubtask(taskIdx, title) }
            onToggleSubtaskRequested: function(taskIdx, subIdx) { dataManager.toggleSubtask(taskIdx, subIdx) }
            onDeleteSubtaskRequested: function(taskIdx, subIdx) { dataManager.deleteSubtask(taskIdx, subIdx) }
            onRenameSubtaskRequested: function(taskIdx, subIdx, newTitle) { dataManager.renameSubtask(taskIdx, subIdx, newTitle) }
            onAddNestedSubtaskRequested: function(taskIdx, subIdx, title) { dataManager.addNestedSubtask(taskIdx, subIdx, title) }
            onToggleNestedSubtaskRequested: function(taskIdx, subIdx, nestedIdx) { dataManager.toggleNestedSubtask(taskIdx, subIdx, nestedIdx) }
            onDeleteNestedSubtaskRequested: function(taskIdx, subIdx, nestedIdx) { dataManager.deleteNestedSubtask(taskIdx, subIdx, nestedIdx) }
            onRenameNestedSubtaskRequested: function(taskIdx, subIdx, nestedIdx, newTitle) { dataManager.renameNestedSubtask(taskIdx, subIdx, nestedIdx, newTitle) }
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
        dataManager.addTask(title, list.isHabitList ? (icon || "") : "", type);
    }

    function addHabit(title, icon, type) {
        dataManager.addTask(title, icon, type);
    }
}
