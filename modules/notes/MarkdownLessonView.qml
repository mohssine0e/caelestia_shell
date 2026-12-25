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
import "../../utils/scripts/notes.js" as Logic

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
    signal lessonMoved(string lessonId, string topic)
    signal relatedRequested(string lessonId, string topic)
    property var allTopics: []
    property var allLessons: []
    readonly property var relatedLessons: {
        const ids = root.relatedLessonIds.split(",").map(item => item.trim()).filter(item => item.length > 0);
        const result = [];
        for (const id of ids) {
            const found = (root.allLessons || []).find(item => item.id === id);
            if (found)
                result.push(found);
        }
        return result;
    }
    property string rawMarkdown: ""
    property string revision: ""
    property string lessonTitle: ""
    property string lessonTopic: ""
    readonly property string displayTitle: {
        const title = root.lessonTitle || qsTr("Lesson");
        const topic = root.lessonTopic.trim();
        if (!topic)
            return title;
        const escaped = topic.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        if (title.toLowerCase() === topic.toLowerCase())
            return title;
        if (new RegExp("^" + escaped + "\\s*[—–\\-:|·]\\s*", "i").test(title))
            return title;
        return topic + " · " + title;
    }
    property bool editMode: false
    property bool aiOpen: false
    property bool askInputOpen: false
    property string fillScope: "lesson"
    property real _askInputHeight: 34
    property var _answerCache: ({})
    property string _lastLessonId: ""
    readonly property bool aiHasContent: Logic.aiHasContent(root.askInputOpen, root.answer, root.suggestions.length)
    readonly property var suggestionGroups: {
        const groups = Logic.groupSuggestions(root.suggestions);
        const labels = {
            new_lesson: qsTr("New subconcepts"),
            add: qsTr("Additions"),
            replace: qsTr("Replacements"),
            remove: qsTr("Removals")
        };
        for (const group of groups)
            group.label = labels[group.action] || group.action;
        return groups;
    }
    property string answer: ""
    property string errorMessage: ""
    property string requestId: ""
    property var externalReview: null
    property string _loadedLessonId: ""
    property string relatedLessonIds: ""
    property string moveError: ""
    property bool moving: false
    property var suggestions: []
    property bool canUndo: false
    property var pending: ({})
    readonly property bool busy: lessonWorker.running
    property string selectionText: ""
    property string selectionContext: ""
    property var selectionEditor: null
    property real selectionAnchorX: 0
    property real selectionAnchorY: 0
    property string selectionAction: ""
    property string selectionState: "idle"
    property string selectionOutput: ""
    property string selectionError: ""
    property string selectionRequestId: ""
    property int selectionSerial: 0
    property var _selectionPending: null
    property var _selectionProcessPayload: ({})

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

    function updateSelection(editor): void {
        const selected = String(editor.selectedText || "").replace(/\u2029/g, "\n").trim()
        if (!selected) {
            if (root.selectionEditor === editor) root.closeSelectionPopup()
            return
        }
        const start = Math.max(0, editor.selectionStart - 180)
        const end = Math.min(editor.length, editor.selectionEnd + 180)
        const excerpt = String(editor.text || "").slice(start, end).replace(/\u2029/g, "\n")
        const context = excerpt.slice(0, 500)
        const rect = editor.positionToRectangle(editor.selectionEnd)
        const anchor = editor.mapToItem(root, rect.x, rect.y + rect.height)
        if (root.selectionText !== selected || root.selectionContext !== context) {
            root.selectionSerial += 1
            root.selectionRequestId = ""
            root._selectionPending = null
            if (notesSelectionProc.running) notesSelectionProc.running = false
            root.selectionState = "idle"
            root.selectionOutput = ""
            root.selectionError = ""
        }
        root.selectionEditor = editor
        root.selectionText = selected
        root.selectionContext = context
        root.selectionAnchorX = anchor.x
        root.selectionAnchorY = anchor.y
    }

    function closeSelectionPopup(): void {
        root.selectionSerial += 1
        root.selectionRequestId = ""
        root._selectionPending = null
        if (notesSelectionProc.running) notesSelectionProc.running = false
        root.selectionEditor = null
        root.selectionText = ""
        root.selectionContext = ""
        root.selectionState = "idle"
        root.selectionOutput = ""
        root.selectionError = ""
    }

    function launchSelectionRequest(): void {
        if (notesSelectionProc.running || !root._selectionPending) return
        const request = root._selectionPending
        root._selectionPending = null
        root._selectionProcessPayload = request.payload
        notesSelectionProc.requestId = request.payload.request_id
        notesSelectionProc.command = ["python3", Quickshell.shellPath("scripts/assistant_api.py"), request.action, "--stdin-json"]
        notesSelectionProc.running = true
    }

    function runSelectionAction(action: string): void {
        if (!root.selectionText || !["explain", "translate", "examples"].includes(action)) return
        if (root.selectionText.length > 4000) {
            root.selectionAction = action
            root.selectionError = qsTr("Select up to 4,000 characters for this action.")
            root.selectionState = "failed"
            return
        }
        root.selectionSerial += 1
        root.selectionRequestId = "notes_selection_" + root.selectionSerial
        root.selectionAction = action
        root.selectionState = "waiting"
        root.selectionOutput = ""
        root.selectionError = ""
        root._selectionPending = {
            action: action,
            payload: {
                request_id: root.selectionRequestId,
                selection_only: true,
                text: root.selectionText,
                selection_context: root.selectionContext
            }
        }
        if (notesSelectionProc.running) notesSelectionProc.running = false
        else root.launchSelectionRequest()
    }

    Process {
        id: notesSelectionProc
        property string requestId: ""
        stdinEnabled: true
        onStarted: write(JSON.stringify(root._selectionProcessPayload) + "\n")
        stdout: SplitParser {
            onRead: data => {
                try {
                    const message = JSON.parse(data.trim())
                    if (!message.request_id || message.request_id !== root.selectionRequestId
                            || message.request_id !== notesSelectionProc.requestId) return
                    if (message.type === "chunk") {
                        root.selectionOutput += String(message.text || "")
                        root.selectionState = "streaming"
                    } else if (message.type === "done") {
                        root.selectionState = "done"
                    } else if (message.type === "error") {
                        root.selectionError = message.message || qsTr("Could not complete this action.")
                        root.selectionState = "failed"
                    }
                } catch (e) { }
            }
        }
        onExited: {
            if (root._selectionPending) {
                Qt.callLater(() => root.launchSelectionRequest())
                return
            }
            if (notesSelectionProc.requestId === root.selectionRequestId
                    && (root.selectionState === "waiting" || root.selectionState === "streaming")) {
                root.selectionError = qsTr("The request ended unexpectedly.")
                root.selectionState = "failed"
            }
        }
    }

    function applyReview(review): void {
        root.askInputOpen = false
        root.externalReview = review || null
        root._consumeReview()
    }

    function clearAnswer(): void {
        root.answer = ""
        if (root.lessonId)
            root._answerCache[root.lessonId] = ""
    }

    function buildSuggestionDiff(proposal): var {
        return Logic.buildSuggestionDiff(proposal);
    }

    function _consumeReview(): void {
        const review = root.externalReview
        if (!review || !root.lessonId)
            return
        if (review.lessonId && review.lessonId !== root.lessonId) {
            root.externalReview = null
            return
        }
        if (root._loadedLessonId !== root.lessonId)
            return
        if (review.answer)
            root.answer = review.answer
        if (review.question)
            questionInput.text = review.question
        if (review.requestId)
            root.requestId = review.requestId
        if (review.suggestions && review.suggestions.length)
            root.suggestions = review.suggestions
        if (root.lessonId && root.answer)
            root._answerCache[root.lessonId] = root.answer
        if (root.answer || root.suggestions.length)
            root.aiOpen = true
        root.askInputOpen = false
        root.externalReview = null
    }

    function finish(text): void {
        try {
            const result = JSON.parse(text)
            if (root.pending.id !== root.lessonId) {
                Qt.callLater(() => root.run("read"))
                return
            }
            if (!result.success) {
                if (root.pending.action === "move-lesson") {
                    root.moving = false
                    root.moveError = result.error || qsTr("The lesson could not be moved.")
                } else {
                    root.errorMessage = result.error || qsTr("Lesson action failed.")
                }
                return
            }
            root.rawMarkdown = result.content || ""
            root.revision = result.revision || ""
            root.lessonTitle = result.lesson?.title || ""
            root.lessonTopic = result.lesson?.topic || ""
            root.relatedLessonIds = (result.lesson?.related || []).join(", ")
            if (root.pending.action === "move-lesson") {
                root.moveError = ""
                root.moving = false
                root.lessonsChanged()
                if (result.lesson_id)
                    root.lessonMoved(result.lesson_id, result.topic || "")
                return
            }
            root.suggestions = result.suggestions || []
            root.canUndo = !!result.can_undo
            root._loadedLessonId = root.lessonId
            if (root.pending.action === "ask" || root.pending.action === "fill") {
                root.answer = result.answer || ""
                root.requestId = result.request_id || ""
                root.aiOpen = true
                if (root.pending.action === "fill")
                    root.askInputOpen = false
                if (root.lessonId && root.answer)
                    root._answerCache[root.lessonId] = root.answer
            } else {
                root.requestId = root.suggestions.length ? root.suggestions[0].request_id : ""
            }
            if (root.pending.action === "save") root.editMode = false
            if (root.pending.action === "save" || root.pending.action === "accept" || root.pending.action === "accept-all"
                    || root.pending.action === "undo") root.lessonsChanged()
            root._consumeReview()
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
                    const headingText = heading[2].trim()
                    if (heading[1].length === 1 && headingText === root.lessonTitle) {
                        continue;
                    }
                    if (blocks.length === 0 && root.lessonTitle
                            && headingText.toLowerCase() === root.lessonTitle.trim().toLowerCase()) {
                        continue;
                    }
                    blocks.push({ kind: "heading", level: heading[1].length, content: headingText })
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
        if (root._lastLessonId && root._lastLessonId !== root.lessonId && root.answer)
            root._answerCache[root._lastLessonId] = root.answer
        root._lastLessonId = root.lessonId
        root.editMode = false
        previewList.contentY = 0
        root.aiOpen = false
        root.askInputOpen = false
        root.answer = root.lessonId ? (root._answerCache[root.lessonId] || "") : ""
        root.requestId = ""
        root.lessonTitle = ""
        root.lessonTopic = ""
        root.relatedLessonIds = ""
        root.moving = false
        root.moveError = ""
        root.suggestions = []
        root.revision = ""
        root._loadedLessonId = ""
        if (root.externalReview && root.externalReview.lessonId
                && root.externalReview.lessonId !== root.lessonId)
            root.externalReview = null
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
                    text: root.displayTitle
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.title.small
                    elide: Text.ElideRight
                }
                HeaderAction {
                    actionIcon: "auto_awesome"
                    label: qsTr("Ask AI")
                    visible: !root.readOnly
                    onTriggered: {
                        if (root.askInputOpen) {
                            root.askInputOpen = false
                            if (!root.aiHasContent)
                                root.aiOpen = false
                        } else {
                            root.askInputOpen = true
                            root.aiOpen = true
                            Qt.callLater(() => questionInput.forceActiveFocus())
                        }
                    }
                }
                HeaderAction {
                    actionIcon: "tune"
                    label: qsTr("Scope: %1").arg(root.fillScope === "topic" ? qsTr("Topic") : qsTr("Lesson"))
                    visible: !root.readOnly
                    enabled: !root.busy && !root.editMode && !!root.revision
                    onTriggered: root.fillScope = root.fillScope === "topic" ? "lesson" : "topic"
                }
                HeaderAction {
                    actionIcon: "lightbulb"
                    label: root.busy ? qsTr("Thinking…")
                        : (root.suggestions.length > 0 ? qsTr("Fill gaps · %1").arg(root.suggestions.length) : qsTr("Fill gaps"))
                    running: root.busy && root.pending.action === "fill"
                    visible: !root.readOnly
                    enabled: !root.busy && !root.editMode && !!root.revision
                    onTriggered: {
                        root.askInputOpen = false
                        root.run("fill", { scope: root.fillScope })
                    }
                }
                HeaderAction {
                    actionIcon: "undo"
                    label: qsTr("Undo")
                    visible: root.canUndo
                    enabled: !root.busy && !root.editMode
                    onTriggered: root.run("undo")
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
                    actionIcon: "drive_file_move"
                    label: qsTr("Move")
                    visible: !root.readOnly && !root.editMode
                    enabled: !root.busy
                    onTriggered: root.moving = !root.moving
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

        RowLayout {
            Layout.fillWidth: true
            visible: root.relatedLessons.length > 0
            spacing: 6
            StyledText {
                text: qsTr("Related")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
            }
            Flow {
                Layout.fillWidth: true
                spacing: 5
                Repeater {
                    model: root.relatedLessons
                    delegate: Rectangle {
                        id: relatedChip
                        required property var modelData
                        implicitWidth: relatedLabel.implicitWidth + 14
                        implicitHeight: 22
                        radius: 6
                        color: Colours.palette.m3surfaceContainerHigh
                        StyledText {
                            id: relatedLabel
                            anchors.centerIn: parent
                            text: relatedChip.modelData.topic + " · " + relatedChip.modelData.subconcept
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.label.small
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.relatedRequested(relatedChip.modelData.id, relatedChip.modelData.topic)
                        }
                    }
                }
            }
        }

        Rectangle {
            id: movePanel
            Layout.fillWidth: true
            visible: root.moving && !root.readOnly && !root.editMode
            implicitHeight: moveColumn.implicitHeight + 16
            radius: Tokens.rounding.small
            color: Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.65)
            ColumnLayout {
                id: moveColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    StyledText {
                        text: qsTr("Move to course")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }
                    TextInput {
                        id: moveCourseInput
                        Layout.fillWidth: true
                        text: root.lessonTopic
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.body.small
                        selectByMouse: true
                        clip: true
                        enabled: !root.busy
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: moveCourseInput.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.7)
                        }
                    }
                    CompactButton {
                        text: root.busy ? qsTr("Moving…") : qsTr("Move")
                        type: ButtonBase.Tonal
                        enabled: !root.busy && !!moveCourseInput.text.trim()
                        onClicked: {
                            root.moveError = ""
                            root.run("move-lesson", { course: moveCourseInput.text.trim() })
                        }
                    }
                    CompactButton {
                        text: qsTr("Cancel")
                        type: ButtonBase.Text
                        enabled: !root.busy
                        onClicked: root.moving = false
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 5
                    Repeater {
                        model: root.allTopics
                        delegate: Rectangle {
                            id: moveTopicChip
                            required property var modelData
                            implicitWidth: moveTopicLabel.implicitWidth + 14
                            implicitHeight: 22
                            radius: 6
                            color: moveCourseInput.text.trim().toLowerCase() === modelData.toLowerCase()
                                ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerHigh
                            StyledText {
                                id: moveTopicLabel
                                anchors.centerIn: parent
                                text: moveTopicChip.modelData
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.label.small
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    moveCourseInput.text = moveTopicChip.modelData
                                    root.moveError = ""
                                }
                            }
                        }
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !!root.moveError
                    text: root.moveError
                    color: Colours.palette.m3error
                    font: Tokens.font.label.small
                    wrapMode: Text.Wrap
                }
            }
        }

        Rectangle {
            id: aiPanel
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? Math.min(330, aiColumn.implicitHeight + 16) : 0
            visible: root.aiOpen && !root.editMode && root.aiHasContent
            opacity: root.busy && root.pending.action === "fill" ? 0.55 : 1
            Behavior on opacity { NumberAnimation { duration: 120 } }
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
                TextArea {
                    id: questionInput
                    visible: root.askInputOpen
                    Layout.fillWidth: true
                    Layout.preferredHeight: root._askInputHeight
                    placeholderText: qsTr("Ask about this lesson…")
                    color: Colours.palette.m3onSurface
                    wrapMode: TextEdit.Wrap
                    font: Tokens.font.body.small
                    background: Rectangle {
                        radius: Tokens.rounding.small
                        color: Colours.palette.m3surfaceContainerLow
                        border.width: 1
                        border.color: questionInput.activeFocus ? Colours.palette.m3primary : Colours.palette.m3outlineVariant
                    }
                    onContentHeightChanged: root._askInputHeight = Math.min(72, Math.max(34, contentHeight + 14))
                    onTextChanged: if (!text.length) root._askInputHeight = 34
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape) {
                            root.askInputOpen = false
                            if (!root.aiHasContent)
                                root.aiOpen = false
                            event.accepted = true;
                            return;
                        }
                        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                && !(event.modifiers & Qt.ShiftModifier)) {
                            if (!root.busy && questionInput.text.trim())
                                root.run("ask", { question: questionInput.text })
                            event.accepted = true;
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    CompactButton {
                        visible: root.askInputOpen
                        text: root.busy ? qsTr("Thinking…") : qsTr("Ask")
                        type: ButtonBase.Tonal
                        enabled: !root.busy && !!questionInput.text.trim()
                        onClicked: root.run("ask", { question: questionInput.text })
                    }
                    CompactButton {
                        visible: root.askInputOpen
                        text: qsTr("Close")
                        type: ButtonBase.Text
                        onClicked: {
                            root.askInputOpen = false
                            root.aiOpen = false
                        }
                    }
                    CompactButton {
                        visible: !root.askInputOpen && (!!root.answer || root.suggestions.length > 0)
                        text: qsTr("Ask a follow-up…")
                        type: ButtonBase.Text
                        enabled: !root.busy
                        onClicked: {
                            root.askInputOpen = true
                            root.aiOpen = true
                            Qt.callLater(() => {
                                questionInput.forceActiveFocus()
                                questionInput.cursorPosition = questionInput.length
                            })
                        }
                    }
                    Item { Layout.fillWidth: true }
                    CompactButton {
                        visible: root.suggestions.length > 0
                        text: qsTr("Accept all (%1)").arg(root.suggestions.length)
                        type: ButtonBase.Text
                        enabled: !root.busy
                        onClicked: root.run("accept-all", {})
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
                            spacing: 6
                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Answer")
                                color: Colours.palette.m3primary
                                font: Tokens.font.label.small
                            }
                            CompactButton {
                                visible: !root.readOnly
                                text: qsTr("Make a note")
                                type: ButtonBase.Text
                                enabled: !root.busy && !!root.answer
                                onClicked: root.run("stage-answer", { id: root.lessonId, answer: root.answer })
                            }
                            Item {
                                implicitWidth: 18
                                implicitHeight: 18
                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: "content_copy"
                                    color: Colours.palette.m3onSurfaceVariant
                                    fontStyle: Tokens.font.icon.size(12).build()
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Quickshell.clipboardText = root.answer
                                }
                            }
                            Item {
                                implicitWidth: 18
                                implicitHeight: 18
                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: "close"
                                    color: Colours.palette.m3onSurfaceVariant
                                    fontStyle: Tokens.font.icon.size(12).build()
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.clearAnswer()
                                }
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
                    model: root.suggestionGroups
                    delegate: ColumnLayout {
                        id: suggestionGroup
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 6
                        StyledText {
                            Layout.fillWidth: true
                            text: suggestionGroup.modelData.label + " (" + suggestionGroup.modelData.items.length + ")"
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                        Repeater {
                            model: suggestionGroup.modelData.items
                            delegate: Rectangle {
                                id: suggestionCard
                                required property var modelData
                                property bool expanded: false
                                readonly property var diffLines: root.buildSuggestionDiff(suggestionCard.modelData)
                                readonly property bool collapsible: diffLines.length > 6
                                readonly property var visibleDiffLines: collapsible && !expanded ? diffLines.slice(0, 6) : diffLines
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
                                    Rectangle {
                                        Layout.fillWidth: true
                                        visible: suggestionCard.diffLines.length > 0
                                        implicitHeight: diffColumn.implicitHeight + 8
                                        radius: Tokens.rounding.small
                                        color: Colours.palette.m3surface
                                        Column {
                                            id: diffColumn
                                            x: 6
                                            y: 4
                                            width: parent.width - 12
                                            spacing: 1
                                            Repeater {
                                                model: suggestionCard.visibleDiffLines
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    width: diffColumn.width
                                                    implicitHeight: diffLine.implicitHeight + 2
                                                    color: modelData.kind === "added" ? Qt.alpha(Colours.palette.m3primary, 0.14)
                                                        : (modelData.kind === "removed" ? Qt.alpha(Colours.palette.m3error, 0.14) : "transparent")
                                                    StyledText {
                                                        id: diffLine
                                                        x: 3
                                                        width: parent.width - 6
                                                        text: (modelData.kind === "added" ? "+ " : (modelData.kind === "removed" ? "- " : "  "))
                                                            + (modelData.text.length > 0 ? modelData.text : " ")
                                                        color: modelData.kind === "removed" ? Colours.palette.m3error : Colours.palette.m3onSurface
                                                        font: Tokens.font.mono.small
                                                        wrapMode: Text.Wrap
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    CompactButton {
                                        Layout.alignment: Qt.AlignLeft
                                        visible: suggestionCard.collapsible
                                        text: suggestionCard.expanded ? qsTr("Show less") : qsTr("Show all (%1 lines)").arg(suggestionCard.diffLines.length)
                                        type: ButtonBase.Text
                                        onClicked: suggestionCard.expanded = !suggestionCard.expanded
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
                                id: bulletText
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
                                onSelectedTextChanged: root.updateSelection(bulletText)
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
                    onSelectedTextChanged: if (selectedText.trim()) root.updateSelection(mdText)
                }

                TextEdit {
                    id: headingText
                    visible: blockDelegate.modelData.kind === "heading"
                    width: parent.width
                    text: blockDelegate.modelData.content || ""
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WordWrap
                    textFormat: TextEdit.PlainText
                    selectionColor: Qt.alpha(Colours.palette.m3primary, 0.35)
                    selectedTextColor: Colours.palette.m3onSurface
                    color: blockDelegate.modelData.level === 2 ? Colours.palette.m3primary : Colours.palette.m3onSurface
                    font: Qt.font({
                        family: Tokens.font.title.small.family,
                        pixelSize: blockDelegate.modelData.level === 1 ? 18
                            : blockDelegate.modelData.level === 2 ? 15
                            : blockDelegate.modelData.level === 3 ? 14 : 13,
                        weight: Font.Medium
                    })
                    onSelectedTextChanged: if (selectedText.trim()) root.updateSelection(headingText)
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
                                onSelectedTextChanged: if (selectedText.trim()) root.updateSelection(codeEdit)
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

    Item {
        id: selectionPopup
        visible: root.selectionText.length > 0 && !root.editMode
        z: 30
        width: Math.min(420, root.width - 12)
        height: selectionPopupColumn.implicitHeight
        x: Math.max(6, Math.min(root.selectionAnchorX, root.width - width - 6))
        y: {
            const below = root.selectionAnchorY + 6
            if (below + height <= root.height - 6) return below
            return Math.max(6, Math.min(root.selectionAnchorY - height - 12, root.height - height - 6))
        }

        StyledRect {
            anchors.fill: parent
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surfaceContainerHigh
            border.width: 1
            border.color: Colours.palette.m3outlineVariant
        }

        ColumnLayout {
            id: selectionPopupColumn
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.margins: 4
                spacing: 0

                IconTextButton {
                    type: IconTextButton.Text
                    icon: "help_outline"
                    text: qsTr("Explain")
                    font: Tokens.font.label.small
                    horizontalPadding: 4
                    verticalPadding: 5
                    onClicked: root.runSelectionAction("explain")
                }
                IconTextButton {
                    type: IconTextButton.Text
                    icon: "translate"
                    text: qsTr("Translate")
                    font: Tokens.font.label.small
                    horizontalPadding: 4
                    verticalPadding: 5
                    onClicked: root.runSelectionAction("translate")
                }
                IconTextButton {
                    type: IconTextButton.Text
                    icon: "lightbulb_outline"
                    text: qsTr("Examples")
                    font: Tokens.font.label.small
                    horizontalPadding: 4
                    verticalPadding: 5
                    onClicked: root.runSelectionAction("examples")
                }
                IconTextButton {
                    type: IconTextButton.Text
                    icon: "content_copy"
                    text: qsTr("Copy")
                    font: Tokens.font.label.small
                    horizontalPadding: 4
                    verticalPadding: 5
                    onClicked: Quickshell.clipboardText = root.selectionText
                }
                Item { Layout.fillWidth: true }
                IconButton {
                    type: IconButton.Text
                    icon: "close"
                    implicitWidth: 24
                    implicitHeight: 24
                    onClicked: root.closeSelectionPopup()
                }
            }

            Rectangle {
                visible: root.selectionState !== "idle"
                Layout.fillWidth: true
                height: 1
                color: Colours.palette.m3outlineVariant
            }

            Item {
                visible: root.selectionState !== "idle"
                Layout.fillWidth: true
                implicitHeight: 128

                StyledText {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.leftMargin: 10
                    anchors.topMargin: 7
                    text: root.selectionState === "failed" ? qsTr("Action failed")
                        : root.selectionAction === "translate" ? qsTr("Translation")
                        : root.selectionAction === "examples" ? qsTr("Examples") : qsTr("Explanation")
                    font: Tokens.font.label.small
                    color: root.selectionState === "failed" ? Colours.palette.m3error : Colours.palette.m3primary
                }

                Flickable {
                    anchors.fill: parent
                    anchors.topMargin: 28
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    anchors.bottomMargin: 7
                    contentWidth: width
                    contentHeight: selectionResult.implicitHeight
                    clip: true

                    TextEdit {
                        id: selectionResult
                        width: parent.width
                        readOnly: true
                        selectByMouse: true
                        cursorVisible: false
                        textFormat: TextEdit.MarkdownText
                        wrapMode: TextEdit.Wrap
                        font: Tokens.font.body.small
                        color: root.selectionState === "failed" ? Colours.palette.m3error : Colours.palette.m3onSurface
                        text: root.selectionState === "failed" ? root.selectionError
                            : root.selectionOutput.length > 0 ? root.selectionOutput
                            : root.selectionState === "done" ? qsTr("No response received.") : qsTr("Thinking…")
                    }
                }
            }
        }
    }

    Keys.onPressed: event => {
        if (!root.aiOpen || root.busy || root.editMode || root.suggestions.length === 0)
            return;
        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                && (event.modifiers & Qt.ControlModifier)) {
            root.run("accept-all", {});
            event.accepted = true;
        } else if (event.key === Qt.Key_Return && (event.modifiers & Qt.AltModifier)) {
            root.run("accept", { suggestion_id: root.suggestions[0].id });
            event.accepted = true;
        } else if ((event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete)
                && (event.modifiers & Qt.ControlModifier)) {
            root.run("dismiss", { suggestion_id: root.suggestions[0].id });
            event.accepted = true;
        }
    }

    TapHandler {
        enabled: selectionPopup.visible
        onTapped: eventPoint => {
            const position = eventPoint.position
            const insidePopup = position.x >= selectionPopup.x
                && position.x <= selectionPopup.x + selectionPopup.width
                && position.y >= selectionPopup.y
                && position.y <= selectionPopup.y + selectionPopup.height
            if (!insidePopup) root.closeSelectionPopup()
        }
    }
}
