pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

Rectangle {
    id: root

    color: Colours.palette.m3surface

    property string lessonId: ""
    property string filePath: ""
    property bool readOnly: false
    signal lessonsChanged()
    property string rawMarkdown: ""
    property string revision: ""
    property string lessonTitle: ""
    property bool editMode: false
    property bool quickMode: false
    property bool aiOpen: false
    property string answer: ""
    property string errorMessage: ""
    property string requestId: ""
    property var suggestions: []
    property bool canUndo: false
    property var pending: ({})
    readonly property bool busy: lessonWorker.running

    function run(action, fields = ({})): void {
        if (!root.lessonId || root.busy) return
        root.errorMessage = ""
        root.pending = Object.assign({ id: root.lessonId, action: action }, fields)
        lessonWorker.command = ["python3", Quickshell.shellPath("scripts/markdown_lessons.py"), action]
        lessonWorker.running = true
    }

    function finish(text): void {
        try {
            const result = JSON.parse(text)
            if (root.pending.id !== root.lessonId) {
                Qt.callLater(() => root.run("read"))
                return
            }
            if (!result.success) {
                root.errorMessage = result.error || qsTr("Lesson action failed.")
                return
            }
            root.rawMarkdown = result.content || ""
            root.revision = result.revision || ""
            root.lessonTitle = result.lesson?.title || ""
            root.suggestions = result.suggestions || []
            root.canUndo = !!result.can_undo
            if (root.pending.action === "ask" || root.pending.action === "fill") {
                root.answer = result.answer || ""
                root.requestId = result.request_id || ""
                root.aiOpen = true
            } else {
                root.requestId = root.suggestions.length ? root.suggestions[0].request_id : ""
            }
            if (root.pending.action === "save") root.editMode = false
            if (root.pending.action === "accept" || root.pending.action === "accept-all"
                    || root.pending.action === "undo") root.lessonsChanged()
        } catch (e) {
            root.errorMessage = qsTr("The lesson backend returned an invalid response.")
        }
    }

    Process {
        id: lessonWorker
        stdinEnabled: true
        onStarted: write(JSON.stringify(root.pending) + "\n")
        stdout: StdioCollector { onStreamFinished: root.finish(text) }
    }

    // Split markdown into prose, code, and diagram blocks.
    readonly property var parsedBlocks: {
        let text = (root.rawMarkdown || "").replace(/^---\n[\s\S]*?\n---\n/, "");
        if (root.quickMode) {
            const recall = text.match(/^## Quick recall\s*$/m)
            if (recall) {
                const following = text.slice(recall.index + recall[0].length).search(/^## /m)
                const end = following < 0 ? text.length : recall.index + recall[0].length + following
                text = text.slice(0, text.indexOf("\n## ")) + "\n\n" + text.slice(recall.index, end)
            }
        }
        if (!text)
            return [];

        const lines = text.split("\n");
        const blocks = [];
        let mdBuffer = [];
        let inFence = false;
        let fenceLang = "";
        let fenceBuffer = [];

        function flushMd() {
            const joined = mdBuffer.join("\n").trim();
            if (joined)
                blocks.push({ kind: "markdown", content: joined });
            mdBuffer = [];
        }

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const fenceMatch = line.match(/^```([a-zA-Z0-9_-]*)\s*$/);
            if (fenceMatch) {
                if (!inFence) {
                    flushMd();
                    inFence = true;
                    fenceLang = (fenceMatch[1] || "").toLowerCase();
                    fenceBuffer = [];
                } else {
                    const content = fenceBuffer.join("\n").trim();
                    if (fenceLang === "diagram") {
                        blocks.push({ kind: "diagram", diagram: root.parseDiagram(content) });
                    } else {
                        blocks.push({ kind: "code", language: fenceLang || "text", content: content });
                    }
                    inFence = false;
                    fenceLang = "";
                    fenceBuffer = [];
                }
            } else if (inFence) {
                fenceBuffer.push(line);
            } else {
                mdBuffer.push(line);
            }
        }
        flushMd();
        return blocks;
    }

    function parseDiagram(text: string): var {
        const lines = (text || "").split("\n").map(l => l.trim()).filter(Boolean);
        let title = qsTr("Diagram");
        const nodesMap = ({});
        const edges = [];
        const depth = ({});

        function ensureNode(label: string): string {
            const id = label.replace(/[^a-zA-Z0-9_]/g, "_");
            if (!nodesMap[id]) {
                nodesMap[id] = { id: id, label: label };
                depth[id] = 0;
            }
            return id;
        }

        for (const line of lines) {
            if (line.toLowerCase().startsWith("title:")) {
                title = line.slice(6).trim();
                continue;
            }
            const arrowMatch = line.match(/^(.+?)\s*(?:-->|->)\s*(.+)$/);
            if (arrowMatch) {
                const fromId = ensureNode(arrowMatch[1].trim());
                const toId = ensureNode(arrowMatch[2].trim());
                edges.push({ from: fromId, to: toId });
                depth[toId] = Math.max(depth[toId] || 0, (depth[fromId] || 0) + 1);
            }
        }

        const layers = [];
        for (const id of Object.keys(nodesMap)) {
            const d = depth[id] || 0;
            while (layers.length <= d)
                layers.push([]);
            layers[d].push(id);
        }

        return {
            title: title,
            nodes: Object.values(nodesMap),
            edges: edges,
            layers: layers
        };
    }

    FileView {
        id: mdFile

        path: root.filePath
        preload: true
        watchChanges: true
        onLoaded: if (!root.editMode) root.rawMarkdown = text()
        onFileChanged: {
            if (!root.editMode) root.run("read")
        }
    }

    onFilePathChanged: {
        root.editMode = false;
        mdFile.reload();
    }

    onLessonIdChanged: {
        root.editMode = false
        root.aiOpen = false
        root.answer = ""
        root.requestId = ""
        root.lessonTitle = ""
        root.suggestions = []
        root.revision = ""
        if (root.lessonId) Qt.callLater(() => root.run("read"))
    }

    Component.onCompleted: {
        const txt = mdFile.text();
        if (txt)
            root.rawMarkdown = txt;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            StyledText {
                Layout.fillWidth: true
                text: root.lessonTitle || qsTr("Lesson")
                color: Colours.palette.m3onSurface
                font: Tokens.font.title.small
                elide: Text.ElideRight
            }
            TextButton {
                text: root.quickMode ? qsTr("Full lesson") : qsTr("Quick recall")
                type: ButtonBase.Text
                visible: !root.editMode && !root.readOnly
                onClicked: {
                    root.quickMode = !root.quickMode
                    previewList.contentY = 0
                }
            }
            TextButton {
                text: qsTr("Ask AI")
                type: ButtonBase.Text
                visible: !root.readOnly
                onClicked: root.aiOpen = !root.aiOpen
            }
            TextButton {
                text: root.busy ? qsTr("Thinking…") : qsTr("Fill gaps")
                type: ButtonBase.Text
                visible: !root.readOnly
                enabled: !root.busy && !root.editMode && !!root.revision
                onClicked: {
                    root.aiOpen = true
                    root.run("fill")
                }
            }
            TextButton {
                text: root.editMode ? qsTr("Save") : qsTr("Edit")
                type: ButtonBase.Tonal
                visible: !root.readOnly
                enabled: !root.busy && !!root.revision
                onClicked: {
                    if (root.editMode) root.run("save", { content: editorArea.text, revision: root.revision })
                    else {
                        editorArea.text = root.rawMarkdown
                        root.editMode = true
                    }
                }
            }
            TextButton {
                visible: root.editMode
                text: qsTr("Cancel")
                type: ButtonBase.Text
                onClicked: root.editMode = false
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: !!root.errorMessage
            text: root.errorMessage
            color: Colours.palette.m3error
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        Flickable {
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? Math.min(275, aiColumn.implicitHeight + 12) : 0
            visible: root.aiOpen && !root.editMode
            contentWidth: width
            contentHeight: aiColumn.implicitHeight + 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: aiColumn
                width: parent.width
                spacing: 8
                TextArea {
                    id: questionInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: 72
                    placeholderText: qsTr("Ask about this lesson or request a change…")
                    color: Colours.palette.m3onSurface
                    wrapMode: TextEdit.Wrap
                    font: Tokens.font.body.small
                    background: Rectangle {
                        radius: Tokens.rounding.small
                        color: Colours.palette.m3surfaceContainerLow
                        border.width: 1
                        border.color: Colours.palette.m3outlineVariant
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    TextButton {
                        text: root.busy ? qsTr("Thinking…") : qsTr("Ask")
                        type: ButtonBase.Tonal
                        enabled: !root.busy && !!questionInput.text.trim()
                        onClicked: root.run("ask", { question: questionInput.text })
                    }
                    Item { Layout.fillWidth: true }
                    TextButton {
                        visible: root.suggestions.length > 0
                        text: qsTr("Accept all (%1)").arg(root.suggestions.length)
                        type: ButtonBase.Text
                        enabled: !root.busy
                        onClicked: root.run("accept-all", { request_id: root.requestId })
                    }
                    TextButton {
                        visible: root.canUndo
                        text: qsTr("Undo")
                        type: ButtonBase.Text
                        enabled: !root.busy
                        onClicked: root.run("undo")
                    }
                }
                SelectableText {
                    Layout.fillWidth: true
                    visible: !!root.answer
                    text: root.answer
                    markdown: true
                    font: Tokens.font.body.small
                }
                Repeater {
                    model: root.suggestions
                    delegate: Rectangle {
                        id: suggestionCard
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: suggestionColumn.implicitHeight + 16
                        radius: Tokens.rounding.small
                        color: Colours.palette.m3surfaceContainerLow
                        border.width: 1
                        border.color: Colours.palette.m3outlineVariant
                        ColumnLayout {
                            id: suggestionColumn
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            spacing: 5
                            StyledText {
                                Layout.fillWidth: true
                                text: (suggestionCard.modelData.action === "new_lesson"
                                    ? qsTr("NEW SUBCONCEPT") : suggestionCard.modelData.action.toUpperCase()) + " · "
                                    + (suggestionCard.modelData.heading || qsTr("End of lesson"))
                                color: Colours.palette.m3primary
                                font: Tokens.font.label.small
                            }
                            SelectableText {
                                Layout.fillWidth: true
                                visible: !!suggestionCard.modelData.before
                                text: qsTr("Before: ") + suggestionCard.modelData.before
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.mono.small
                            }
                            SelectableText {
                                Layout.fillWidth: true
                                visible: !!suggestionCard.modelData.after
                                text: qsTr("After: ") + suggestionCard.modelData.after
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.mono.small
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: suggestionCard.modelData.reason || ""
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.body.small
                                wrapMode: Text.WordWrap
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Item { Layout.fillWidth: true }
                                TextButton {
                                    text: qsTr("Dismiss")
                                    type: ButtonBase.Text
                                    enabled: !root.busy
                                    onClicked: root.run("dismiss", { suggestion_id: suggestionCard.modelData.id })
                                }
                                TextButton {
                                    text: suggestionCard.modelData.action === "new_lesson" ? qsTr("Create lesson")
                                        : (suggestionCard.modelData.action === "add" ? qsTr("Append to .md") : qsTr("Apply change"))
                                    type: ButtonBase.Tonal
                                    enabled: !root.busy
                                    onClicked: root.run("accept", { suggestion_id: suggestionCard.modelData.id })
                                }
                            }
                        }
                    }
                }
            }
        }

        // Rendered Markdown + Diagram + Code view
        ListView {
            id: previewList

            visible: !root.editMode
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 14
            model: root.parsedBlocks

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: previewList
            }

            delegate: Item {
                id: blockDelegate

                required property var modelData
                width: previewList.width
                implicitHeight: {
                    if (modelData.kind === "diagram")
                        return diagramLoader.implicitHeight;
                    if (modelData.kind === "code")
                        return codeCard.implicitHeight;
                    return mdText.implicitHeight;
                }

                // Prose / Headings / Lists / Blockquotes
                TextEdit {
                    id: mdText

                    visible: blockDelegate.modelData.kind === "markdown"
                    width: Math.min(parent.width, 760)
                    text: blockDelegate.modelData.content || ""
                    textFormat: TextEdit.MarkdownText
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WordWrap
                    color: Colours.palette.m3onSurface
                    selectionColor: Qt.alpha(Colours.palette.m3primary, 0.35)
                    selectedTextColor: Colours.palette.m3onSurface
                    font: Qt.font({
                        family: Tokens.font.body.medium.family,
                        pixelSize: 15,
                        weight: Tokens.font.body.medium.weight
                    })
                }

                // Vector Diagram
                DiagramCard {
                    id: diagramLoader

                    visible: blockDelegate.modelData.kind === "diagram"
                    width: parent.width
                    expanded: true
                    diagram: blockDelegate.modelData.diagram || ({})
                }

                // Code Card with language badge + copy button
                Rectangle {
                    id: codeCard

                    property bool copied: false

                    visible: blockDelegate.modelData.kind === "code"
                    width: parent.width
                    implicitHeight: codeCol.implicitHeight + 18
                    radius: Tokens.rounding.small
                    color: Colours.palette.m3surfaceContainerLow
                    border.width: 1
                    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)

                    ColumnLayout {
                        id: codeCol

                        anchors.fill: parent
                        anchors.margins: 9
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true

                            Rectangle {
                                radius: 4
                                color: Qt.alpha(Colours.palette.m3primary, 0.16)
                                implicitWidth: langLabel.implicitWidth + 12
                                implicitHeight: 22

                                StyledText {
                                    id: langLabel
                                    anchors.centerIn: parent
                                    text: String(blockDelegate.modelData.language || "TEXT").toUpperCase()
                                    color: Colours.palette.m3primary
                                    font: Qt.font({
                                        family: Tokens.font.mono.small.family,
                                        pixelSize: 11,
                                        weight: Font.Bold
                                    })
                                }
                            }

                            Item { Layout.fillWidth: true }

                            IconButton {
                                icon: codeCard.copied ? "check" : "content_copy"
                                type: ButtonBase.Text
                                padding: 4
                                onClicked: {
                                    Quickshell.clipboardText = blockDelegate.modelData.content || "";
                                    codeCard.copied = true;
                                    copyTimer.restart();
                                }
                            }

                            Timer {
                                id: copyTimer
                                interval: 1200
                                onTriggered: codeCard.copied = false
                            }
                        }

                        Flickable {
                            Layout.fillWidth: true
                            implicitHeight: Math.min(320, codeEdit.implicitHeight)
                            contentWidth: Math.max(width, codeEdit.implicitWidth)
                            contentHeight: codeEdit.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            TextEdit {
                                id: codeEdit
                                text: blockDelegate.modelData.content || ""
                                readOnly: true
                                selectByMouse: true
                                color: Colours.palette.m3onSurface
                                font: Qt.font({
                                    family: Tokens.font.mono.medium.family,
                                    pixelSize: 13
                                })
                                wrapMode: TextEdit.NoWrap
                            }
                        }
                    }
                }
            }
        }

        // Raw Markdown Editor
        ScrollView {
            visible: root.editMode
            Layout.fillWidth: true
            Layout.fillHeight: true

            TextArea {
                id: editorArea

                color: Colours.palette.m3onSurface
                font: Qt.font({
                    family: Tokens.font.mono.medium.family,
                    pixelSize: 13
                })
                wrapMode: TextEdit.Wrap
                background: Rectangle {
                    radius: Tokens.rounding.small
                    color: Colours.palette.m3surfaceContainerLow
                    border.width: 1
                    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
                }
            }
        }
    }
}
