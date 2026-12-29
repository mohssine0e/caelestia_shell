pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils

StyledRect {
    id: root

    property bool isExpanded: false
    property string activeNoteId: "today"
    property int activeGroupIndex: 0
    property var groups: []
    property bool addingGroup: false
    property string editingGroupId: ""
    property bool isSyncing: false

    readonly property string dataPath: `${Paths.data}/tasks/daily_focus.json`

    function findGroup(id) {
        if (!root.groups) return null
        for (var i = 0; i < root.groups.length; i++) {
            if (root.groups[i].id === id) return root.groups[i]
        }
        return null
    }

    readonly property var currentGroup: findGroup(root.activeNoteId) || (root.groups && root.groups.length > 0 ? root.groups[0] : null)
    readonly property string currentNoteText: currentGroup ? (currentGroup.note || "") : ""

    Layout.fillWidth: true
    radius: Tokens.rounding.small
    color: Colours.palette.m3surfaceContainer
    border.width: 1
    border.color: root.isExpanded ? Qt.alpha(Colours.palette.m3tertiary, 0.4)
                                  : Qt.alpha(Colours.palette.m3tertiary, 0.16)
    clip: true

    implicitHeight: root.isExpanded
        ? Math.max(110, mainCol.implicitHeight + Tokens.padding.small * 2)
        : headerRow.implicitHeight + Tokens.padding.small * 2

    Behavior on implicitHeight {
        Anim { type: Anim.FastSpatial }
    }
    Behavior on border.color {
        CAnim {}
    }

    // ── Persistence ──────────────────────────────────────────────
    StoreRecovery {
        id: storageRecovery
        storePath: root.dataPath
        onBackedUp: {
            Toaster.toast(Tr.tr("Daily notes file was unreadable"), Tr.tr("A copy is saved at %1").arg(storageRecovery.backupPath), "warning")
            root.writeStorage()
        }
        onBackupFailed: Toaster.toast(Tr.tr("Daily notes file is unreadable"), Tr.tr("Could not back it up. Changes are paused."), "error")
    }

    FileView {
        id: storage
        path: root.dataPath
        watchChanges: true
        onFileChanged: {
            if (!root.isExpanded && !saveTimer.running)
                storage.reload()
        }

        onLoaded: {
            try {
                var raw = JSON.parse(text())
                if (!raw || typeof raw !== "object" || Array.isArray(raw)) throw new Error("invalid shape")
                root.isExpanded = false // Always collapsed by default on open

                if (Array.isArray(raw.groups) && raw.groups.length > 0) {
                    root.groups = raw.groups
                } else if (raw.note !== undefined) {
                    root.groups = [
                        { id: "today", title: "Today", note: raw.note || "" },
                        { id: "work", title: "Work", note: "" }
                    ]
                } else {
                    root.groups = [
                        { id: "today", title: "Today", note: "" },
                        { id: "work", title: "Work", note: "" }
                    ]
                }

                if (raw.activeNoteId && root.findGroup(raw.activeNoteId)) {
                    root.activeNoteId = raw.activeNoteId
                } else {
                    var idx = typeof raw.activeGroup === "number" ? Math.max(0, Math.min(raw.activeGroup, root.groups.length - 1)) : 0
                    root.activeNoteId = root.groups[idx] ? root.groups[idx].id : "today"
                }
                root.activeGroupIndex = Math.max(0, root.groups.findIndex(g => g.id === root.activeNoteId))

                syncEditorText()
            } catch (e) {
                console.warn("[DailyFocusBanner] parse error:", e)
                root.initDefaultGroups()
                storageRecovery.markCorrupt()
            }
        }

        onLoadFailed: function(err) {
            root.initDefaultGroups()
            if (err === FileViewError.FileNotFound) {
                root.requestSave()
            } else {
                storageRecovery.markCorrupt()
            }
        }
    }

    function initDefaultGroups() {
        root.groups = [
            { id: "today", title: "Today", note: "" },
            { id: "work", title: "Work", note: "" }
        ]
        root.activeNoteId = "today"
        root.activeGroupIndex = 0
        root.isExpanded = false
        syncEditorText()
    }

    function editor() {
        return scratchpadLoader.item ? scratchpadLoader.item.editor : null
    }

    function syncEditorText() {
        const input = root.editor()
        if (!input) return
        var g = root.findGroup(root.activeNoteId)
        var targetText = (g && g.note) ? g.note : ""
        root.isSyncing = true
        input.text = targetText
        root.isSyncing = false
    }

    function switchToNote(targetId) {
        if (!targetId || targetId === root.activeNoteId) return

        // 1. Commit whatever was in the editor to the old note before switching
        const input = root.editor()
        if (input && root.activeNoteId) {
            var oldGrp = root.findGroup(root.activeNoteId)
            if (oldGrp && oldGrp.note !== input.text) {
                oldGrp.note = input.text
            }
        }

        // 2. Set new active ID
        root.activeNoteId = targetId
        var idx = root.groups.findIndex(g => g.id === targetId)
        if (idx !== -1) root.activeGroupIndex = idx

        root.editingGroupId = ""

        // 3. Atomically load new note text into editor with sync guard
        var newGrp = root.findGroup(targetId)
        var newText = (newGrp && newGrp.note) ? newGrp.note : ""
        if (input) {
            root.isSyncing = true
            input.text = newText
            root.isSyncing = false
        }

        requestSave()
    }

    onIsExpandedChanged: {
        if (root.isExpanded) {
            syncEditorText()
        } else {
            root.editingGroupId = ""
            root.addingGroup = false
        }
        requestSave()
    }

    Timer {
        id: saveTimer
        interval: 350
        onTriggered: root.writeStorage()
    }

    function writeStorage() {
        if (!storageRecovery.writesAllowed) return
        var payload = {
            date: new Date().toISOString().slice(0, 10),
            activeNoteId: root.activeNoteId,
            activeGroup: root.activeGroupIndex,
            expanded: root.isExpanded,
            groups: root.groups
        }
        storage.setText(JSON.stringify(payload, null, 2))
    }

    // Write immediately if an edit is still waiting out the debounce, so leaving
    // the editor cannot lose the last keystrokes.
    function flushSave() {
        if (!saveTimer.running) return
        saveTimer.stop()
        root.writeStorage()
    }

    // True when `item` is this banner or one of its descendants.
    function isWithinBanner(item) {
        var p = item
        while (p) {
            if (p === root) return true
            p = p.parent
        }
        return false
    }

    // Interacting with any other part of the popout collapses the note editor
    // and commits the pending edit. Only fires when focus was inside the banner
    // first, so reopening the popout does not immediately collapse a note that
    // was left expanded.
    readonly property Item windowActiveFocus: Window.activeFocusItem
    property Item _prevFocus: null
    onWindowActiveFocusChanged: {
        const wasInside = root.isWithinBanner(root._prevFocus)
        root._prevFocus = root.windowActiveFocus
        if (!root.isExpanded || !wasInside) return
        if (root.isWithinBanner(root.windowActiveFocus)) return
        root.flushSave()
        root.isExpanded = false
    }

    function requestSave() {
        if (!storageRecovery.writesAllowed) return
        saveTimer.restart()
    }

    function updateActiveNote(newText) {
        var g = root.findGroup(root.activeNoteId)
        if (!g) return
        if (g.note === newText) return
        g.note = newText
        requestSave()
    }

    function addGroup(title) {
        var t = (title || "").trim()
        if (!t) {
            root.addingGroup = false
            return
        }
        var newId = String(Date.now())
        var newGrp = {
            id: newId,
            title: t,
            note: ""
        }
        var copy = root.groups.slice()
        copy.push(newGrp)
        root.groups = copy

        root.addingGroup = false
        root.isExpanded = true
        root.switchToNote(newId)

        Qt.callLater(() => {
            const input = root.editor()
            if (input) input.forceActiveFocus()
        })
    }

    function renameGroup(id, newTitle) {
        var t = (newTitle || "").trim()
        if (!t || !id) {
            root.editingGroupId = ""
            return
        }
        var g = root.findGroup(id)
        if (g) {
            g.title = t
            // Trigger property update
            root.groups = root.groups.slice()
            requestSave()
        }
        root.editingGroupId = ""
    }

    function removeGroup(id) {
        if (root.groups.length <= 1) return
        var copy = root.groups.filter(g => g.id !== id)
        root.groups = copy

        if (root.activeNoteId === id) {
            var nextGrp = copy[0]
            root.activeNoteId = nextGrp ? nextGrp.id : "today"
            root.activeGroupIndex = 0
            syncEditorText()
        } else {
            root.activeGroupIndex = Math.max(0, root.groups.findIndex(g => g.id === root.activeNoteId))
        }

        root.editingGroupId = ""
        requestSave()
    }

    // ── Main Layout ──────────────────────────────────────────────
    ColumnLayout {
        id: mainCol
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            margins: Tokens.padding.small
            leftMargin: Tokens.padding.medium
            rightMargin: Tokens.padding.small
        }
        spacing: 6

        // ── Notes switcher ────────────────────────────────────────
        RowLayout {
            id: headerRow
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            spacing: 8

            Flickable {
                id: notesScroll
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                contentWidth: Math.max(width, noteSwitcher.implicitWidth)
                contentHeight: height
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                WheelHandler {
                    target: notesScroll
                    orientation: Qt.Vertical
                    onWheel: event => {
                        notesScroll.contentX = Math.max(0, Math.min(notesScroll.contentWidth - notesScroll.width,
                            notesScroll.contentX - event.angleDelta.y))
                    }
                }

                BtnSwitcher {
                    id: noteSwitcher
                    y: (notesScroll.height - height) / 2
                    model: root.groups.map(group => ({ text: group.title || Tr.tr("Untitled"), value: group.id }))
                    currentValue: root.isExpanded ? root.activeNoteId : ""
                    allowReclick: true
                    showOnlyActiveText: false
                    givenHeight: 38
                    backgroundColor: Colours.palette.m3surfaceContainerLow
                    borderColor: Qt.alpha(Colours.palette.m3outlineVariant, 0.55)
                    onActivated: id => {
                        if (id === root.activeNoteId) {
                            root.isExpanded = !root.isExpanded
                        } else {
                            root.switchToNote(id)
                            root.isExpanded = true
                        }
                    }
                }
            }

            IconButton {
                visible: !root.addingGroup
                type: IconButton.Text
                icon: "add"
                onClicked: {
                    root.addingGroup = true
                    root.editingGroupId = ""
                    Qt.callLater(() => addGroupField.forceActiveFocus())
                }
            }
            StyledTextField {
                id: addGroupField
                visible: root.addingGroup
                Layout.preferredWidth: 200
                placeholderText: Tr.tr("Group title")
                onAccepted: {
                    root.addGroup(text)
                    clear()
                }
                Keys.onEscapePressed: {
                    clear()
                    root.addingGroup = false
                }
            }

            IconButton {
                visible: root.isExpanded && !root.addingGroup && !root.editingGroupId
                type: IconButton.Text
                icon: "edit"
                onClicked: {
                    root.editingGroupId = root.activeNoteId
                    renameGroupField.text = root.currentGroup?.title || ""
                    Qt.callLater(() => {
                        renameGroupField.forceActiveFocus()
                        renameGroupField.selectAll()
                    })
                }
            }
            StyledTextField {
                id: renameGroupField
                visible: !!root.editingGroupId
                Layout.preferredWidth: 150
                placeholderText: Tr.tr("Rename note")
                onAccepted: {
                    root.renameGroup(root.editingGroupId, text)
                    focus = false
                }
                Keys.onEscapePressed: {
                    root.editingGroupId = ""
                    focus = false
                }
            }

            ShakeDeleteButton {
                visible: root.isExpanded && root.groups.length > 1 && root.activeNoteId !== "today"
                Layout.alignment: Qt.AlignVCenter
                onConfirmed: root.removeGroup(root.activeNoteId)
            }
        }

        // Faint horizontal separator line (visible only when expanded)
        StyledRect {
            id: sep
            Layout.fillWidth: true
            implicitHeight: 1
            color: Colours.palette.m3tertiary
            opacity: root.isExpanded ? 0.2 : 0
            visible: root.isExpanded

            Behavior on opacity { CAnim {} }
        }

        // ── Active Group Multi-Line Scratchpad (Expanded Only) ───
        // Lazy: the editor is only created while the banner is expanded.
        Loader {
            id: scratchpadLoader
            active: root.isExpanded
            visible: active
            Layout.fillWidth: true
            Layout.preferredHeight: item ? item.implicitHeight : 0

            sourceComponent: Flickable {
                id: flick
                property alias editor: scratchpadInput
                implicitHeight: Math.min(320, Math.max(70, scratchpadInput.contentHeight + 16))
                contentWidth: width
                contentHeight: Math.max(implicitHeight, scratchpadInput.contentHeight + 16)
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                function ensureVisible(r) {
                    if (contentY >= r.y)
                        contentY = r.y
                    else if (contentY + height <= r.y + r.height + 8)
                        contentY = r.y + r.height + 8 - height
                }

                TextEdit {
                    id: scratchpadInput
                    width: flick.width
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.small
                    selectionColor: Qt.alpha(Colours.palette.m3tertiary, 0.35)
                    selectedTextColor: Colours.palette.m3onSurface
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    renderType: TextEdit.NativeRendering

                    Component.onCompleted: {
                        // At this point scratchpadLoader.item is not set yet,
                        // so root.syncEditorText() would no-op. Seed directly.
                        const g = root.findGroup(root.activeNoteId)
                        root.isSyncing = true
                        text = (g && g.note) ? g.note : ""
                        root.isSyncing = false
                    }

                    StyledText {
                        anchors.fill: parent
                        visible: !scratchpadInput.text && !scratchpadInput.activeFocus
                        text: Tr.tr("• Write notes for %1 here...").arg(root.currentGroup ? root.currentGroup.title : "this note")
                        font: scratchpadInput.font
                        color: Qt.alpha(Colours.palette.m3onSurface, 0.45)
                        opacity: 0.6
                    }

                    onCursorRectangleChanged: {
                        flick.ensureVisible(cursorRectangle)
                    }

                    onTextEdited: {
                        if (root.isSyncing) return
                        root.updateActiveNote(text)
                    }

                    Keys.onEscapePressed: event => {
                        focus = false
                        root.isExpanded = false
                        event.accepted = true
                    }
                }
            }
        }
    }
}
