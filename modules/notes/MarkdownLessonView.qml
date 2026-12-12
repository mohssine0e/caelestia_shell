pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services

Rectangle {
    id: root

    color: Colours.palette.m3surface

    property string lessonId: ""
    property string targetHeading: ""
    property string filePath: ""
    property bool readOnly: false
    property bool deletePending: false
    property bool deletionEnabled: true
    signal lessonsChanged()
    signal deleteRequested()
    property string rawMarkdown: ""
    property string revision: ""
    property string lessonTitle: ""
    property bool editMode: false
    property bool aiOpen: false
    property string answer: ""
    property string errorMessage: ""
    property string requestId: ""
    property var suggestions: []
    property bool canUndo: false
    property var pending: ({})
    readonly property bool busy: lessonWorker.running

    component HeaderAction: Item {
        id: action
        required property string actionIcon
        required property string label
        property bool running: false
        signal triggered()
        implicitWidth: actionRow.implicitWidth
        implicitHeight: 28
        opacity: enabled ? (actionMouse.containsMouse ? 1 : 0.72) : 0.38
        Behavior on opacity { NumberAnimation { duration: 120 } }

        Row {
            id: actionRow
            anchors.centerIn: parent
            spacing: 5
            Item {
                visible: !!action.actionIcon || action.running
                width: 16
                height: 16
                MaterialIcon {
                    anchors.centerIn: parent
                    visible: !action.running
                    text: action.actionIcon
                    color: Colours.palette.m3onSurfaceVariant
                    fill: 0
                    fontStyle: Tokens.font.icon.size(12).build()
                }
                CircularIndicator {
                    anchors.centerIn: parent
                    visible: action.running
                    running: visible
                    implicitSize: 16
                }
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: action.label
                color: Colours.palette.m3onSurfaceVariant
                font: Qt.font({ family: Tokens.font.label.small.family, pixelSize: 12,
                    weight: Tokens.font.label.small.weight })
            }
        }
        MouseArea {
            id: actionMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: action.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: action.triggered()
        }
    }

    component CompactButton: TextButton {
        font: Tokens.font.label.small
        horizontalPadding: 7
        verticalPadding: 3
        defaultRadius: Tokens.rounding.small
    }

    function run(action, fields = ({})): void {
        if (!root.lessonId || root.busy) return
        root.errorMessage = ""
        root.pending = Object.assign({ id: root.lessonId, action: action }, fields)
        lessonWorker.command = ["python3", Quickshell.shellPath("scripts/markdown_lessons.py"), action]
        lessonWorker.stdinEnabled = true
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
            if (root.pending.action === "save" || root.pending.action === "accept" || root.pending.action === "accept-all"
                    || root.pending.action === "undo") root.lessonsChanged()
        } catch (e) {
            root.errorMessage = qsTr("The lesson backend returned an invalid response.")
        }
    }

    Process {
        id: lessonWorker
        stdinEnabled: true
        onStarted: {
            write(JSON.stringify(root.pending) + "\n")
            stdinEnabled = false
        }
        stdout: StdioCollector { onStreamFinished: root.finish(text) }
    }

    // Split markdown into prose, code, and diagram blocks.
    readonly property var parsedBlocks: {
        let text = (root.rawMarkdown || "").replace(/^---\n[\s\S]*?\n---\n/, "");
        if (!text)
            return [];

        const lines = text.split("\n");
        const blocks = [];
        let mdBuffer = [];
        let inFence = false;
        let fenceLang = "";
        let fenceBuffer = [];

        function flushMd() {
            let prose = [];
            let bullets = [];
            function flushProse() {
                const joined = prose.join("\n").trim();
                if (joined) blocks.push({ kind: "markdown", content: joined });
                prose = [];
            }
            function flushBullets() {
                if (bullets.length) blocks.push({ kind: "bullets", items: bullets });
                bullets = [];
            }
            for (const line of mdBuffer) {
                const bullet = line.match(/^(\s*)[-*+]\s+(.+)$/);
                if (bullet) {
                    flushProse();
                    bullets.push({ text: bullet[2], depth: Math.min(2, Math.floor(bullet[1].length / 2)) });
                } else if (!line.trim() && bullets.length) {
                    flushBullets();
                } else if (bullets.length && /^\s+\S/.test(line)) {
                    bullets[bullets.length - 1].text += "\n" + line.trim();
                } else {
                    flushBullets();
                    prose.push(line);
                }
            }
            flushBullets();
            flushProse();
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
                    } else if (fenceLang === "toolcard") {
                        try {
                            const parsed = JSON.parse(content);
                            const commands = parsed && Array.isArray(parsed.commands)
                                ? parsed.commands.map(command => {
                                    if (!command || typeof command !== "object")
                                        return null;
                                    const cmd = typeof command.cmd === "string" ? command.cmd
                                        : typeof command.command === "string" ? command.command : "";
                                    if (!cmd.trim())
                                        return null;
                                    return {
                                        cmd: cmd,
                                        desc: typeof command.desc === "string" ? command.desc
                                            : typeof command.description === "string" ? command.description : ""
                                    };
                                }).filter(command => command !== null)
                                : [];
                            if (!commands.length)
                                throw new Error("Toolcard needs at least one command.");
                            blocks.push({
                                kind: "toolcard",
                                data: {
                                    title: typeof parsed.title === "string" ? parsed.title : "",
                                    description: typeof parsed.description === "string" ? parsed.description : "",
                                    commands: commands
                                }
                            });
                        } catch (e) {
                            blocks.push({ kind: "code", language: "json", content: content });
                        }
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
                const heading = line.match(/^(#{1,6})\s+(.+?)\s*#*\s*$/)
                if (heading) {
                    flushMd()
                    if (heading[1].length === 1 && heading[2] === root.lessonTitle) {
                        continue;
                    }
                    blocks.push({ kind: "heading", level: heading[1].length, content: heading[2] })
                } else {
                    mdBuffer.push(line)
                }
            }
        }
        flushMd();
        return blocks;
    }

    function parseDiagram(text: string): var {
        const lines = (text || "").split("\n").map(l => l.trim()).filter(Boolean);
        let title = qsTr("Diagram");
        let caption = "";
        const nodesMap = ({});
        const idsByLabel = ({});
        const edges = [];
        const depth = ({});

        function ensureNode(label: string): string {
            if (idsByLabel[label]) return idsByLabel[label];
            const id = "node_" + Object.keys(nodesMap).length;
            idsByLabel[label] = id;
            nodesMap[id] = { id: id, label: label };
            depth[id] = 0;
            return id;
        }

        for (const line of lines) {
            if (line.toLowerCase().startsWith("title:")) {
                title = line.slice(6).trim();
                continue;
            }
            if (line.toLowerCase().startsWith("caption:")) {
                caption = line.slice(8).trim();
                continue;
            }
            const arrowMatch = line.match(/^(.+?)\s*(?:-->|->)\s*(.+)$/);
            if (arrowMatch) {
                const fromId = ensureNode(arrowMatch[1].trim());
                const toId = ensureNode(arrowMatch[2].trim());
                edges.push({ from: fromId, to: toId });
            }
        }

        const ids = Object.keys(nodesMap);
        const indegree = ({});
        for (const id of ids) indegree[id] = 0;
        for (const edge of edges) indegree[edge.to]++;
        const ready = ids.filter(id => indegree[id] === 0);
        while (ready.length) {
            const id = ready.shift();
            for (const edge of edges) {
                if (edge.from !== id) continue;
                depth[edge.to] = Math.max(depth[edge.to], depth[id] + 1);
                indegree[edge.to]--;
                if (indegree[edge.to] === 0) ready.push(edge.to);
            }
        }
        const layers = [];
        for (const id of ids) {
            const d = depth[id] || 0;
            while (layers.length <= d)
                layers.push([]);
            layers[d].push(id);
        }
        for (let level = 1; level < layers.length; level++) {
            const previous = layers[level - 1];
            layers[level].sort((a, b) => {
                function rank(id) {
                    const parents = edges.filter(edge => edge.to === id)
                        .map(edge => previous.indexOf(edge.from)).filter(index => index >= 0);
                    return parents.length ? parents.reduce((sum, index) => sum + index, 0) / parents.length
                        : previous.length / 2;
                }
                return rank(a) - rank(b) || ids.indexOf(a) - ids.indexOf(b);
            });
        }

        return {
            title: title,
            caption: caption,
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
            if (!root.editMode) {
                root.run("read")
                root.lessonsChanged()
            }
        }
    }

    onFilePathChanged: {
        root.editMode = false;
        mdFile.reload();
    }

    onLessonIdChanged: {
        root.editMode = false
        previewList.contentY = 0
        root.aiOpen = false
        root.answer = ""
        root.requestId = ""
        root.lessonTitle = ""
        root.suggestions = []
        root.revision = ""
        if (root.lessonId) Qt.callLater(() => root.run("read"))
    }

    function revealHeading(): void {
        if (!root.targetHeading) {
            previewList.contentY = 0
            return
        }
        if (!root.parsedBlocks.length) return
        const index = root.parsedBlocks.findIndex(block => block.kind === "heading" && block.content === root.targetHeading)
        if (index >= 0) Qt.callLater(() => previewList.positionViewAtIndex(index, ListView.Beginning))
    }
    onTargetHeadingChanged: root.revealHeading()
    onParsedBlocksChanged: root.revealHeading()

    Component.onCompleted: {
        const txt = mdFile.text();
        if (txt)
            root.rawMarkdown = txt;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 12

        Rectangle {
            id: lessonHeader
            Layout.fillWidth: true
            implicitHeight: 40
            radius: Tokens.rounding.small
            color: Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.55)

            Elevation {
                anchors.fill: parent
                radius: parent.radius
                level: 1
                opacity: 0.65
                z: -1
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 11
                anchors.rightMargin: 11
                spacing: 8
                StyledText {
                    Layout.fillWidth: true
                    text: root.lessonTitle || qsTr("Lesson")
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.title.small
                    elide: Text.ElideRight
                }
                HeaderAction {
                    actionIcon: "auto_awesome"
                    label: qsTr("Ask AI")
                    visible: !root.readOnly
                    onTriggered: root.aiOpen = !root.aiOpen
                }
                HeaderAction {
                    actionIcon: "lightbulb"
                    label: root.busy ? qsTr("Thinking…") : qsTr("Fill gaps")
                    running: root.busy && root.pending.action === "fill"
                    visible: !root.readOnly
                    enabled: !root.busy && !root.editMode && !!root.revision
                    onTriggered: {
                        root.aiOpen = true
                        root.run("fill")
                    }
                }
                HeaderAction {
                    actionIcon: root.editMode ? "save" : "edit"
                    label: root.editMode ? qsTr("Save") : qsTr("Edit")
                    visible: !root.readOnly
                    enabled: !root.busy && !!root.revision
                    onTriggered: {
                        if (root.editMode) root.run("save", { content: editorArea.text, revision: root.revision })
                        else {
                            editorArea.text = root.rawMarkdown
                            root.editMode = true
                        }
                    }
                }
                HeaderAction {
                    actionIcon: "close"
                    visible: root.editMode
                    label: qsTr("Cancel")
                    onTriggered: root.editMode = false
                }
                HeaderAction {
                    actionIcon: "delete_outline"
                    label: root.deletePending ? qsTr("Confirm delete") : qsTr("Delete lesson")
                    visible: !root.readOnly
                    enabled: root.deletionEnabled && !root.busy && !root.editMode
                    onTriggered: root.deleteRequested()
                }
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

        Rectangle {
            id: aiPanel
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? Math.min(330, aiColumn.implicitHeight + 16) : 0
            visible: root.aiOpen && !root.editMode
            radius: Tokens.rounding.small
            color: Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.65)

            Flickable {
                id: aiScroll
                anchors.fill: parent
                anchors.margins: 8
                contentWidth: width
                contentHeight: aiColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                StyledScrollBar.vertical: StyledScrollBar { flickable: aiScroll }

            ColumnLayout {
                id: aiColumn
                width: parent.width
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Ask about this lesson")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }
                    HeaderAction {
                        actionIcon: "close"
                        label: qsTr("Close")
                        onTriggered: root.aiOpen = false
                    }
                }
                TextArea {
                    id: questionInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: 60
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
                    CompactButton {
                        text: root.busy ? qsTr("Thinking…") : qsTr("Ask")
                        type: ButtonBase.Tonal
                        enabled: !root.busy && !!questionInput.text.trim()
                        onClicked: root.run("ask", { question: questionInput.text })
                    }
                    Item { Layout.fillWidth: true }
                    CompactButton {
                        visible: root.suggestions.length > 0
                        text: qsTr("Accept all (%1)").arg(root.suggestions.length)
                        type: ButtonBase.Text
                        enabled: !root.busy
                        onClicked: root.run("accept-all", { request_id: root.requestId })
                    }
                    CompactButton {
                        visible: root.canUndo
                        text: qsTr("Undo")
                        type: ButtonBase.Text
                        enabled: !root.busy
                        onClicked: root.run("undo")
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    visible: !!root.answer
                    implicitHeight: answerColumn.implicitHeight + 16
                    radius: Tokens.rounding.small
                    color: Colours.palette.m3surfaceContainerHigh
                    ColumnLayout {
                        id: answerColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 8
                        spacing: 5
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Answer")
                                color: Colours.palette.m3primary
                                font: Tokens.font.label.small
                            }
                            HeaderAction {
                                actionIcon: "close"
                                label: qsTr("Dismiss")
                                onTriggered: root.answer = ""
                            }
                        }
                        SelectableText {
                            Layout.fillWidth: true
                            text: root.answer
                            markdown: true
                            font: Tokens.font.body.small
                        }
                    }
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
                                CompactButton {
                                    text: qsTr("Dismiss")
                                    type: ButtonBase.Text
                                    enabled: !root.busy
                                    onClicked: root.run("dismiss", { suggestion_id: suggestionCard.modelData.id })
                                }
                                CompactButton {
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
        }

        // Rendered Markdown + Diagram + Code view
        ListView {
            id: previewList

            visible: !root.editMode
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 10
            model: root.parsedBlocks

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: previewList
            }

            delegate: Item {
                id: blockDelegate

                required property var modelData
                width: previewList.width
                implicitHeight: {
                    if (modelData.kind === "heading")
                        return headingText.implicitHeight;
                    if (modelData.kind === "diagram")
                        return diagramLoader.implicitHeight;
                    if (modelData.kind === "toolcard")
                        return toolCardColumn.implicitHeight;
                    if (modelData.kind === "code")
                        return codeCard.implicitHeight;
                    if (modelData.kind === "bullets")
                        return bulletColumn.implicitHeight;
                    return mdText.implicitHeight;
                }

                Column {
                    id: bulletColumn
                    visible: blockDelegate.modelData.kind === "bullets"
                    width: parent.width
                    spacing: 3
                    Repeater {
                        model: blockDelegate.modelData.items || []
                        delegate: Row {
                            required property var modelData
                            x: modelData.depth * 12
                            width: bulletColumn.width - x
                            spacing: 8
                            Rectangle {
                                width: 4
                                height: 4
                                radius: 2
                                y: 8
                                color: Colours.palette.m3primary
                            }
                            TextEdit {
                                width: parent.width - 12
                                text: parent.modelData.text
                                textFormat: TextEdit.MarkdownText
                                readOnly: true
                                selectByMouse: true
                                wrapMode: TextEdit.WordWrap
                                color: Colours.palette.m3onSurface
                                selectionColor: Qt.alpha(Colours.palette.m3primary, 0.35)
                                selectedTextColor: Colours.palette.m3onSurface
                                font: Qt.font({ family: Tokens.font.body.medium.family, pixelSize: 15,
                                    weight: Tokens.font.body.medium.weight })
                            }
                        }
                    }
                }

                // Prose / Headings / Lists / Blockquotes
                TextEdit {
                    id: mdText

                    visible: blockDelegate.modelData.kind === "markdown"
                    width: parent.width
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

                StyledText {
                    id: headingText
                    visible: blockDelegate.modelData.kind === "heading"
                    width: parent.width
                    text: blockDelegate.modelData.content || ""
                    color: blockDelegate.modelData.level === 2 ? Colours.palette.m3primary : Colours.palette.m3onSurface
                    font: Qt.font({
                        family: Tokens.font.title.small.family,
                        pixelSize: blockDelegate.modelData.level === 1 ? 18
                            : blockDelegate.modelData.level === 2 ? 15
                            : blockDelegate.modelData.level === 3 ? 14 : 13,
                        weight: Font.Medium
                    })
                    wrapMode: Text.WordWrap
                }

                // Vector Diagram
                DiagramCard {
                    id: diagramLoader

                    visible: blockDelegate.modelData.kind === "diagram"
                    width: parent.width
                    expanded: true
                    diagram: blockDelegate.modelData.diagram || ({})
                }

                // Inline Tool Card (from toolcard JSON blocks)
                ColumnLayout {
                    id: toolCardColumn
                    visible: blockDelegate.modelData.kind === "toolcard"
                    width: parent.width
                    ToolCard {
                        Layout.fillWidth: true
                        title: blockDelegate.modelData.data?.title || ""
                        description: blockDelegate.modelData.data?.description || ""
                        commands: blockDelegate.modelData.data?.commands || []
                    }
                }

                // Code Card with language badge + copy button
                Rectangle {
                    id: codeCard

                    property bool copied: false

                    visible: blockDelegate.modelData.kind === "code"
                    width: parent.width
                    implicitHeight: codeCol.implicitHeight + 14
                    radius: Tokens.rounding.small
                    color: Colours.palette.m3surfaceContainerLow
                    border.width: 1
                    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)

                    ColumnLayout {
                        id: codeCol

                        anchors.fill: parent
                        anchors.margins: 7
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true

                            Rectangle {
                                radius: 4
                                color: Qt.alpha(Colours.palette.m3primary, 0.16)
                                implicitWidth: langLabel.implicitWidth + 8
                                implicitHeight: 17

                                StyledText {
                                    id: langLabel
                                    anchors.centerIn: parent
                                    text: String(blockDelegate.modelData.language || "TEXT").toUpperCase()
                                    color: Colours.palette.m3primary
                                    font: Qt.font({
                                        family: Tokens.font.mono.small.family,
                                        pixelSize: 10,
                                        weight: Font.Bold
                                    })
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Item {
                                implicitWidth: 20
                                implicitHeight: 20
                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: codeCard.copied ? "check" : "content_copy"
                                    color: Colours.palette.m3onSurfaceVariant
                                    fontStyle: Tokens.font.icon.size(12).build()
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                    Quickshell.clipboardText = blockDelegate.modelData.content || "";
                                    codeCard.copied = true;
                                    copyTimer.restart();
                                    }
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
