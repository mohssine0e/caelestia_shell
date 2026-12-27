pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import "TitleParse.js" as TitleParse
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    required property var nestedData
    required property int nestedIndex
    required property var parentSubtaskData
    required property string parentSubtaskId
    required property int taskIndex
    required property int subtaskIndex
    property bool isHabitList: false
    property bool isSelected: false
    property bool isEditing: false

    property bool showStreak: false

    property bool isFirst: true
    property bool isLast: true

    signal toggleRequested(int taskIdx, int subIdx, int nestedIdx)
    signal deleteRequested(int taskIdx, int subIdx, int nestedIdx)
    signal renameRequested(int taskIdx, int subIdx, int nestedIdx, string newTitle)
    signal editingStarted(string nestedId)
    signal editingCancelled()

    // ── Tree settings come from SubtaskCard.qml ─────────────────
    // Don't edit tree look here — change the "TREE STYLE" block in
    // SubtaskCard.qml. `treeSpineX` = X of this child's spine (set to the
    // center of the parent's checkbox).
    required property var tree
    required property real treeSpineX

    // Where this row's content starts (same formula as the parent).
    readonly property real contentStartX: treeSpineX + tree.elbowLength + tree.contentGap

        readonly property bool isDone: root.nestedData?.done ?? false
    readonly property string nestedId: root.nestedData?.id ?? ""
    readonly property int streak: root.nestedData?.streak ?? 0
    readonly property int bestStreak: root.nestedData?.bestStreak ?? 0

    readonly property color streakColor: Colours.streakColour(root.streak)
    readonly property color bestStreakColor:
        root.streak >= root.bestStreak ? Colours.favouriteColour : Colours.palette.m3onSurfaceVariant
    readonly property string editPrefill: (function() {
        // Round-trips title + @minutes + link through a rename; only the
        // pieces that actually exist are appended.
        const parts = [root.nestedData?.title ?? ""]
        parts.push("@" + (root.nestedData?.minutes || 0))
        const link = root.nestedData?.link || ""
        if (link) parts.push("!" + link)
        return parts.join(" ")
    })()

    function commitRename(text) {
        // Ignore pure "@minutes" edits — they carry no title.
        if (!TitleParse.hasTitle(text)) {
            root.editingCancelled()
            return
        }
        root.renameRequested(root.taskIndex, root.subtaskIndex, root.nestedIndex, text)
    }

    Layout.fillWidth: true
    implicitHeight: subRow.implicitHeight

    HoverHandler { id: hover }

    // ── TREE LINES ──────────────────────────────────────────────
    // Spine starts at the row's top (touches the parent row / previous
    // sibling). Last child → └ shape, others → ├ shape. Always has a dot.
    TreeConnector {
        anchors.fill: parent
        rowHeight: root.height
        spineX: root.treeSpineX
        isLast: root.isLast
        showDot: true
        selected: root.isSelected

        lineWidth: root.tree.lineWidth
        cornerRadius: root.tree.cornerRadius
        elbowLength: root.tree.elbowLength
        lineColor: root.tree.color
        dotSize: root.tree.dotSize
        dotSizeSelected: root.tree.dotSizeSelected
        dotOpacity: root.tree.dotOpacity
    }

    // ── Selection tint ──────────────────────────────────────────
    // A selected child previously only shifted sideways and grew its tree dot,
    // which was easy to lose in a long tree.
    StyledRect {
        anchors.fill: parent
        anchors.leftMargin: root.contentStartX - Tokens.padding.extraSmall
        anchors.rightMargin: Tokens.padding.extraSmall
        visible: root.isSelected
        color: Qt.alpha(Colours.palette.m3primary, 0.10)
        radius: Tokens.rounding.small
    }

    // ── Content Row ─────────────────────────────────────────────
    RowLayout {
        id: subRow
        anchors.left: parent.left
        anchors.leftMargin: root.contentStartX
                            + (root.isSelected ? root.tree.selectedContentShift : 0)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.spacing.small
        Behavior on anchors.leftMargin { Anim { type: Anim.FastSpatial } }

        // Checkbox
        MaterialIcon {
            text: root.isDone ? "check_circle" : "radio_button_unchecked"
            fontStyle: Tokens.font.icon.small
            color: root.isDone ? Colours.palette.m3primary : Colours.palette.m3onSurface

            opacity: 0.9

            TapHandler {
                cursorShape: Qt.PointingHandCursor
                onTapped: root.toggleRequested(root.taskIndex, root.subtaskIndex, root.nestedIndex)
            }
        }

        // Title (rename inline, same interaction as the parent row)
        StyledText {
            visible: !root.isEditing
            Layout.fillWidth: true
            text: root.nestedData?.title ?? ""
            font: Tokens.font.body.medium
            // Fixed two-line clamp at every state, so selecting a row does not
            // change its height and shift the tree below it.
            elide: Text.ElideRight
            wrapMode: Text.Wrap
            maximumLineCount: 2

            color: root.isDone ? Colours.palette.m3outline : Colours.palette.m3onSurface

            opacity: root.isDone ? 0.6 : 0.8

            TapHandler {
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onDoubleTapped: (eventPoint, button) => {
                    if (button === Qt.LeftButton) root.editingStarted(root.nestedId)
                }
            }
        }

        StyledTextField {
            visible: root.isEditing
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            placeholderFloats: false
            text: root.editPrefill
            placeholderText: Tr.tr("Rename…")
            placeholderTextColor: Colours.palette.m3onSurfaceVariant
            color: Colours.palette.m3onSurface
            background: Rectangle { color: "transparent"; border.width: 0 }
            topPadding: 2
            bottomPadding: 2
            leftPadding: 5
            rightPadding: 5
            Component.onCompleted: {
                if (root.isEditing) {
                    cursorPosition = length
                    forceActiveFocus()
                }
            }
            onVisibleChanged: {
                if (visible) {
                    text = root.editPrefill
                    cursorPosition = text.length
                    forceActiveFocus()
                }
            }
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.commitRename(text)
                    event.accepted = true
                }
            }
            Keys.onEscapePressed: {
                clear()
                focus = false
                root.editingCancelled()
            }
        }

        // Minutes chip → timer dropdown
        RowLayout {
            visible: !root.isHabitList
                     && (root.nestedData?.minutes || 0) > 0
            Layout.alignment: Qt.AlignVCenter

            TaskTimerChip {
                taskId: root.nestedId || `${root.parentSubtaskId}/${root.nestedIndex}`
                taskTitle: root.nestedData?.title ?? ""
                minutes: root.nestedData?.minutes || 0
            }
        }

                // ── Streak (habits only) ────────────────────────────────
        RowLayout {
            id: streakBadge
            visible: root.showStreak
                     && (root.streak > 0 || root.bestStreak > 0)
                     && !root.isEditing
            Layout.leftMargin: Tokens.spacing.small
            Layout.alignment: Qt.AlignVCenter
            spacing: 4

            RowLayout {
                spacing: 2
                MaterialIcon {
                    text: "local_fire_department"
                    fill: 1
                    fontStyle: Tokens.font.icon.small
                    color: root.streakColor
                    Behavior on color { CAnim { duration: 300 } }
                }
                StyledText {
                    text: String(root.streak)
                    font: Tokens.font.label.medium
                    color: root.streakColor
                    Behavior on color { CAnim { duration: 300 } }
                }
            }

            RowLayout {
                spacing: 1
                opacity: root.streak >= root.bestStreak ? 0.8 : 0.3

                MaterialIcon {
                    text: "emoji_events"
                    fontStyle: Tokens.font.icon.small
                    color: root.bestStreakColor
                    fill: root.streak >= root.bestStreak ? 1 : 0
                    Behavior on color { CAnim { duration: 300 } }
                }
                StyledText {
                    text: String(root.bestStreak)
                    font: Tokens.font.label.small
                    color: root.bestStreakColor
                    Behavior on color { CAnim { duration: 300 } }
                }
            }
        }

        // Actions
        RowLayout {
            spacing: 0
            opacity: root.isSelected ? 1 : 0.65
            Behavior on opacity { Anim { type: Anim.DefaultEffects } }

            // Copy this nested row's title to the clipboard; icon flips to
            // "inventory" for 2s as feedback (Notification.vue idiom).
            // Kept out of the way until the row is selected.
            IconButton {
                type: IconButton.Text
                font: Tokens.font.icon.small
                icon: copyTimer.running ? "inventory" : "content_copy"
                visible: root.isSelected
                onClicked: {
                    Quickshell.clipboardText = root.nestedData?.title ?? ""
                    copyTimer.restart()
                }
            }

            // Open the nested row's link in the browser. Hidden when unset.
            IconButton {
                type: IconButton.Text
                font: Tokens.font.icon.small
                icon: "link"
                visible: (root.nestedData?.link ?? "") !== ""
                onClicked: Qt.openUrlExternally(root.nestedData?.link ?? "")
            }

            IconButton {
                type: IconButton.Text
                font: Tokens.font.icon.small
                icon: "edit"
                onClicked: root.editingStarted(root.nestedId)
            }
            // Same shake-to-arm confirmation as the task and subtask rows: a
            // plain single-click delete here removed data with no guard.
            ShakeDeleteButton {
                id: nestedDeleteButton
                onConfirmed: root.deleteRequested(root.taskIndex, root.subtaskIndex, root.nestedIndex)
            }
        }
    }

    Timer {
        id: copyTimer
        interval: 2000
    }
}
