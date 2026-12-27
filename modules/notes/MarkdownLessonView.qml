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
    property string errorMessage: ""
    property string _loadedLessonId: ""
    property string relatedLessonIds: ""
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
    property var linkSuggestions: []
    property string actionNote: ""
    property bool linksBusy: false
    property bool cardsOpen: false
    property var studyCards: []
    property bool cardsBusy: false
    property int cardRevealed: -1
    property bool askOpen: false
    property string askQuestion: ""
    property string askAnswer: ""
    property bool askBusy: false
    property bool quizOpen: false
    property var quizCards: []
    property var quizStats: ({})
    property var quizResults: []
    property int quizIndex: 0
    property bool quizRevealed: false
    property bool quizDone: false
    property bool quizBusy: false
    property bool quizSaving: false
    property string quizNote: ""
    readonly property int quizRight: root.quizResults.filter(item => item.correct).length
    readonly property int quizWrong: root.quizResults.length - root.quizRight
    readonly property var quizCard: root.quizCards.length > root.quizIndex ? root.quizCards[root.quizIndex] : ({})

    component HeaderAction: Item {
        id: action
        required property string actionIcon
        required property string label
        property bool running: false
        property bool active: false
        property bool danger: false
        readonly property color tint: danger ? Colours.palette.m3error
            : active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
        signal triggered()
        implicitWidth: actionRow.implicitWidth + 12
        implicitHeight: 28
        opacity: enabled ? 1 : 0.38
        Behavior on opacity { NumberAnimation { duration: 120 } }

        Rectangle {
            anchors.fill: parent
            radius: Tokens.rounding.small
            color: action.danger ? Qt.alpha(Colours.palette.m3error, actionMouse.containsMouse ? 0.2 : 0.12)
                : action.active ? Qt.alpha(Colours.palette.m3primary, 0.14)
                : actionMouse.containsMouse ? Qt.alpha(Colours.palette.m3onSurface, 0.07) : "transparent"
            Behavior on color { ColorAnimation { duration: 120 } }
        }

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
                    color: action.tint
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
                color: action.tint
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
        lessonWorker.command = ["python3", Quickshell.shellPath("scripts/notes_files.py"), action]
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

    function closePanels(except): void {
        if (except !== "links") {
            root.linkSuggestions = [];
            root.linksBusy = false;
        }
        if (except !== "cards")
            root.cardsOpen = false;
        if (except !== "ask")
            root.askOpen = false;
        if (except !== "quiz")
            root.quizOpen = false;
    }

    function toggleLinks(): void {
        if (root.linkSuggestions.length > 0 || root.linksBusy) {
            root.linkSuggestions = [];
            root.linksBusy = false;
            root.actionNote = "";
            return;
        }
        root.suggestLinks();
    }

    function suggestLinks(): void {
        if (!root.lessonId || root.busy) return;
        root.closePanels("links");
        root.linkSuggestions = [];
        root.actionNote = "";
        root.linksBusy = true;
        root.run("suggest-links");
    }

    function addLink(targetId): void {
        if (!targetId || root.busy) return;
        root.linksBusy = true;
        root.run("add-link", { target_id: targetId });
    }

    function openCards(refresh): void {
        root.closePanels("cards");
        root.cardsOpen = true;
        root.cardRevealed = -1;
        if (root.busy) return;
        root.cardsBusy = true;
        if (refresh) root.studyCards = [];
        root.run("cards", refresh ? { refresh: true } : {});
    }

    function reloadCards(): void {
        root.openCards(true);
    }

    function openAsk(): void {
        root.closePanels("ask");
        root.askOpen = true;
        Qt.callLater(() => askInput.forceActiveFocus());
    }

    function askLesson(): void {
        if (root.busy || !root.askQuestion.trim()) return;
        root.askBusy = true;
        root.askAnswer = "";
        root.run("ask-lesson", { question: root.askQuestion.trim() });
    }

    function cardIsWeak(question): bool {
        const stats = root.quizStats[question];
        return !!stats && (stats.wrong || 0) > (stats.right || 0);
    }

    function orderQuizCards(cards): var {
        const weak = [];
        const rest = [];
        for (const card of cards) {
            if (root.cardIsWeak(card.q)) weak.push(card);
            else rest.push(card);
        }
        return weak.concat(rest);
    }

    function openQuiz(): void {
        if (!root.lessonId || root.busy) return;
        root.closePanels("quiz");
        root.quizOpen = true;
        root.quizBusy = true;
        root.quizCards = [];
        root.quizResults = [];
        root.quizIndex = 0;
        root.quizRevealed = false;
        root.quizDone = false;
        root.quizNote = "";
        root.run("quiz");
    }

    function quizAnswer(correct): void {
        if (!root.quizRevealed || root.quizDone || root.quizCards.length === 0) return;
        if (root.quizIndex >= root.quizCards.length) return;
        const results = root.quizResults.slice();
        results.push({ q: root.quizCards[root.quizIndex].q, correct: !!correct });
        root.quizResults = results;
        if (root.quizIndex + 1 >= root.quizCards.length) {
            root.quizDone = true;
            root.saveQuiz();
        } else {
            root.quizIndex += 1;
            root.quizRevealed = false;
        }
    }

    function saveQuiz(): void {
        if (root.quizSaving || root.quizResults.length === 0) return;
        root.quizSaving = true;
        root.run("quiz-result", { results: root.quizResults });
    }

    function restartQuiz(): void {
        if (root.quizCards.length === 0) return;
        root.quizCards = root.orderQuizCards(root.quizCards);
        root.quizResults = [];
        root.quizIndex = 0;
        root.quizRevealed = false;
        root.quizDone = false;
        root.quizNote = "";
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

    function finish(text): void {
        try {
            const result = JSON.parse(text)
            const action = root.pending.action
            root.linksBusy = false
            root.cardsBusy = false
            root.askBusy = false
            root.quizBusy = false
            root.quizSaving = false
            if (root.pending.id !== root.lessonId) {
                Qt.callLater(() => root.run("read"))
                return
            }
            if (!result.success) {
                root.errorMessage = result.error || qsTr("Lesson action failed.")
                return
            }
            if (action === "read" || action === "save") {
                root.rawMarkdown = result.content || ""
                root.revision = result.revision || ""
                root.lessonTitle = result.lesson?.title || ""
                root.lessonTopic = result.lesson?.topic || ""
                root.relatedLessonIds = (result.lesson?.related || []).join(", ")
                root._loadedLessonId = root.lessonId
                if (action === "save") {
                    root.editMode = false
                    root.lessonsChanged()
                    if (!root.readOnly)
                        summaryTimer.restart()
                }
            } else if (action === "suggest-links") {
                root.linkSuggestions = result.suggestions || []
                root.actionNote = result.message || ""
            } else if (action === "add-link" || action === "summarize") {
                root.linkSuggestions = []
                root.actionNote = result.message || ""
            } else if (action === "cards") {
                root.studyCards = result.cards || []
                root.quizStats = result.stats || ({})
                root.cardsOpen = true
                root.cardRevealed = -1
            } else if (action === "quiz") {
                root.quizStats = result.stats || ({});
                root.quizCards = root.orderQuizCards(result.cards || []);
                root.quizIndex = 0;
                root.quizRevealed = false;
                root.quizDone = false;
                root.quizOpen = true;
            } else if (action === "quiz-result") {
                root.quizStats = result.stats || root.quizStats;
                root.quizNote = result.message || "";
            } else if (action === "ask-lesson") {
                root.askAnswer = result.answer || ""
            }
        } catch (e) {
            root.errorMessage = qsTr("The lesson backend returned an invalid response.")
        }
    }

    Timer {
        id: summaryTimer
        interval: 60
        onTriggered: root.run("summarize")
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
                    blocks.push({ kind: "heading", level: heading[1].length, content: headingText })
                } else {
                    mdBuffer.push(line)
                }
            }
        }
        flushMd();
        if (root.lessonTitle && !(blocks.length && blocks[0].kind === "heading" && blocks[0].level === 1))
            blocks.unshift({ kind: "heading", level: 1, content: root.displayTitle });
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
        root.lessonTitle = ""
        root.lessonTopic = ""
        root.relatedLessonIds = ""
        root.revision = ""
        root._loadedLessonId = ""
        root.linkSuggestions = []
        root.actionNote = ""
        root.linksBusy = false
        root.cardsOpen = false
        root.studyCards = []
        root.cardsBusy = false
        root.cardRevealed = -1
        root.askOpen = false
        root.askQuestion = ""
        root.askAnswer = ""
        root.askBusy = false
        root.quizOpen = false
        root.quizCards = []
        root.quizStats = ({})
        root.quizResults = []
        root.quizIndex = 0
        root.quizRevealed = false
        root.quizDone = false
        root.quizBusy = false
        root.quizSaving = false
        root.quizNote = ""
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
        anchors.margins: 8
        spacing: 8

        StyledText {
            Layout.fillWidth: true
            visible: !!root.errorMessage
            text: root.errorMessage
            color: Colours.palette.m3error
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        StyledText {
            Layout.fillWidth: true
            visible: !!root.actionNote
            text: root.actionNote
            color: Colours.palette.m3primary
            font: Tokens.font.label.small
            wrapMode: Text.Wrap
        }

        Rectangle {
            Layout.fillWidth: true
            visible: root.linkSuggestions.length > 0
            implicitHeight: suggestionColumn.implicitHeight + 20
            radius: Tokens.rounding.small
            color: Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
            opacity: root.linkSuggestions.length > 0 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
            ColumnLayout {
                id: suggestionColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "link"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.size(14).build()
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Suggested related lessons")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                    }
                    CompactButton {
                        text: qsTr("Close")
                        onClicked: {
                            root.linkSuggestions = [];
                            root.actionNote = "";
                        }
                    }
                }
                Repeater {
                    model: root.linkSuggestions
                    delegate: RowLayout {
                        id: suggestionRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 6
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                Layout.fillWidth: true
                                text: suggestionRow.modelData.topic + " · " + suggestionRow.modelData.subconcept
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.label.small
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                visible: !!suggestionRow.modelData.reason
                                text: suggestionRow.modelData.reason
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                                elide: Text.ElideRight
                            }
                        }
                        CompactButton {
                            text: qsTr("Add link")
                            enabled: !root.busy
                            onClicked: root.addLink(suggestionRow.modelData.id)
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            visible: root.quizOpen
            implicitHeight: quizColumn.implicitHeight + 20
            radius: Tokens.rounding.small
            color: Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
            opacity: root.quizOpen ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
            ColumnLayout {
                id: quizColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "quiz"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.size(14).build()
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Quiz")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                    }
                    StyledText {
                        visible: root.quizCards.length > 0 && !root.quizDone
                        text: qsTr("%1 / %2").arg(root.quizIndex + 1).arg(root.quizCards.length)
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }
                    CompactButton {
                        text: qsTr("Close")
                        onClicked: root.quizOpen = false
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: root.quizBusy
                    text: qsTr("Making study cards…")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !root.quizBusy && root.quizCards.length === 0
                    text: qsTr("No cards yet. Open Cards to make study cards first.")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.Wrap
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.quizCards.length > 0 && !root.quizDone
                    spacing: 6
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: quizQuestion.implicitHeight + 16
                        radius: 6
                        color: Colours.palette.m3surface
                        border.width: 1
                        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)
                        StyledText {
                            id: quizQuestion
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            text: String(root.quizCard.q || "")
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.label.medium
                            wrapMode: Text.Wrap
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        visible: root.quizRevealed
                        text: String(root.quizCard.a || "")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                        wrapMode: Text.Wrap
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        CompactButton {
                            visible: !root.quizRevealed
                            text: qsTr("Show answer")
                            onClicked: root.quizRevealed = true
                        }
                        CompactButton {
                            visible: root.quizRevealed
                            text: qsTr("I was right")
                            onClicked: root.quizAnswer(true)
                        }
                        CompactButton {
                            visible: root.quizRevealed
                            text: qsTr("I was wrong")
                            onClicked: root.quizAnswer(false)
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.quizDone
                    spacing: 6
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("You got %1 of %2 right.").arg(root.quizRight).arg(root.quizCards.length)
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.label.medium
                        wrapMode: Text.Wrap
                    }
                    StyledText {
                        Layout.fillWidth: true
                        visible: !!root.quizNote
                        text: root.quizNote
                        color: Colours.palette.m3primary
                        font: Tokens.font.label.small
                        wrapMode: Text.Wrap
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        CompactButton {
                            text: qsTr("Try again")
                            onClicked: root.restartQuiz()
                        }
                        CompactButton {
                            text: qsTr("Close")
                            onClicked: root.quizOpen = false
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            visible: root.askOpen
            implicitHeight: askColumn.implicitHeight + 20
            radius: Tokens.rounding.small
            color: Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
            opacity: root.askOpen ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
            ColumnLayout {
                id: askColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "chat_bubble_outline"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.size(14).build()
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Ask about this lesson")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                    }
                    CompactButton {
                        text: qsTr("Close")
                        onClicked: root.askOpen = false
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: 7
                        color: Colours.palette.m3surface
                        border.width: 1
                        border.color: askInput.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.55)
                        TextInput {
                            id: askInput
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 9
                            anchors.rightMargin: 9
                            text: root.askQuestion
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.body.small
                            selectByMouse: true
                            clip: true
                            onTextEdited: root.askQuestion = text
                            onAccepted: root.askLesson()
                        }
                    }
                    CompactButton {
                        text: root.askBusy ? qsTr("Thinking…") : qsTr("Ask")
                        enabled: !root.busy && root.askQuestion.trim().length > 0
                        onClicked: root.askLesson()
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: root.askBusy && !root.askAnswer
                    text: qsTr("Thinking…")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                }
                Flickable {
                    Layout.fillWidth: true
                    visible: !!root.askAnswer
                    implicitHeight: Math.min(180, askAnswerText.implicitHeight)
                    contentWidth: width
                    contentHeight: askAnswerText.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    StyledText {
                        id: askAnswerText
                        width: parent.width
                        text: root.askAnswer
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.body.small
                        wrapMode: Text.Wrap
                    }
                }
            }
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
                width: Math.min(previewList.width, 820)
                x: Math.max(0, (previewList.width - width) / 2)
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
                        pixelSize: blockDelegate.modelData.level === 1 ? 22
                            : blockDelegate.modelData.level === 2 ? 15
                            : blockDelegate.modelData.level === 3 ? 14 : 13,
                        weight: blockDelegate.modelData.level === 1 ? Font.Bold : Font.Medium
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

        // Study cards: shown at the bottom, above the toolbar.
        Rectangle {
            id: cardsPanel
            Layout.fillWidth: true
            visible: root.cardsOpen && !root.editMode
            implicitHeight: cardsColumn.implicitHeight + 20
            radius: Tokens.rounding.small
            color: Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
            opacity: root.cardsOpen ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }

            ColumnLayout {
                id: cardsColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "style"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.size(14).build()
                    }
                    StyledText {
                        text: qsTr("Study cards")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                    }
                    StyledText {
                        visible: root.studyCards.length > 0
                        text: qsTr("· %1").arg(root.studyCards.length)
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }
                    Item { Layout.fillWidth: true }
                    CompactButton {
                        text: root.cardsBusy ? qsTr("Making…") : qsTr("New cards")
                        enabled: !root.busy
                        onClicked: root.reloadCards()
                    }
                    CompactButton {
                        text: qsTr("Close")
                        onClicked: root.cardsOpen = false
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: root.cardsBusy && root.studyCards.length === 0
                    text: qsTr("Making study cards…")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.studyCards.length === 0 && !root.cardsBusy
                    spacing: 4
                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "style"
                        color: Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.6)
                        fontStyle: Tokens.font.icon.size(24).build()
                    }
                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("No cards yet.")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.label.medium
                    }
                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Press New cards to make study cards for this lesson.")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                        wrapMode: Text.Wrap
                    }
                }
                Flickable {
                    Layout.fillWidth: true
                    visible: root.studyCards.length > 0
                    implicitHeight: Math.min(240, cardsList.implicitHeight)
                    contentWidth: width
                    contentHeight: cardsList.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: cardsList
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: root.studyCards
                            delegate: Rectangle {
                                id: cardItem
                                required property var modelData
                                required property int index
                                readonly property bool revealed: root.cardRevealed === index
                                width: cardsList.width
                                implicitHeight: cardRow.implicitHeight + 16
                                radius: Tokens.rounding.small
                                color: cardHover.hovered ? Colours.palette.m3surfaceContainerHigh : Colours.palette.m3surface
                                border.width: 1
                                border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.45)
                                Behavior on color { ColorAnimation { duration: 120 } }
                                HoverHandler { id: cardHover }
                                RowLayout {
                                    id: cardRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 8
                                    spacing: 8
                                    Rectangle {
                                        Layout.alignment: Qt.AlignTop
                                        implicitWidth: 22
                                        implicitHeight: 22
                                        radius: 11
                                        color: Qt.alpha(Colours.palette.m3primary, 0.14)
                                        StyledText {
                                            anchors.centerIn: parent
                                            text: String(cardItem.index + 1)
                                            color: Colours.palette.m3primary
                                            font: Tokens.font.label.small
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 3
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: cardItem.modelData.q
                                                color: Colours.palette.m3onSurface
                                                font: Tokens.font.label.medium
                                                wrapMode: Text.Wrap
                                            }
                                            Rectangle {
                                                visible: root.cardIsWeak(cardItem.modelData.q)
                                                implicitWidth: weakLabel.implicitWidth + 10
                                                implicitHeight: 18
                                                radius: 9
                                                color: Qt.alpha(Colours.palette.m3error, 0.14)
                                                StyledText {
                                                    id: weakLabel
                                                    anchors.centerIn: parent
                                                    text: qsTr("Weak")
                                                    color: Colours.palette.m3error
                                                    font: Tokens.font.label.small
                                                }
                                            }
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            visible: cardItem.revealed
                                            text: cardItem.modelData.a
                                            color: Colours.palette.m3onSurfaceVariant
                                            font: Tokens.font.body.small
                                            wrapMode: Text.Wrap
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            visible: !cardItem.revealed
                                            text: qsTr("Show answer")
                                            color: Colours.palette.m3primary
                                            font: Tokens.font.label.small
                                        }
                                    }
                                    MaterialIcon {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: cardItem.revealed ? "expand_less" : "expand_more"
                                        color: Colours.palette.m3onSurfaceVariant
                                        fontStyle: Tokens.font.icon.size(16).build()
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.cardRevealed = cardItem.revealed ? -1 : cardItem.index
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            id: lessonToolbar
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
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 8
                Item { Layout.fillWidth: true }
                HeaderAction {
                    actionIcon: "link"
                    label: qsTr("Links")
                    visible: !root.editMode
                    enabled: !root.busy
                    running: root.linksBusy
                    active: root.linkSuggestions.length > 0 || root.linksBusy
                    onTriggered: root.toggleLinks()
                }
                HeaderAction {
                    actionIcon: "style"
                    label: qsTr("Cards")
                    visible: !root.editMode
                    enabled: !root.busy
                    running: root.cardsBusy
                    active: root.cardsOpen
                    onTriggered: root.cardsOpen ? root.cardsOpen = false : root.openCards(false)
                }
                HeaderAction {
                    actionIcon: "quiz"
                    label: qsTr("Quiz")
                    visible: !root.editMode
                    enabled: !root.busy
                    running: root.quizBusy
                    active: root.quizOpen
                    onTriggered: root.quizOpen ? root.quizOpen = false : root.openQuiz()
                }
                HeaderAction {
                    actionIcon: "chat_bubble_outline"
                    label: qsTr("Ask")
                    visible: !root.editMode
                    enabled: !root.busy
                    running: root.askBusy
                    active: root.askOpen
                    onTriggered: root.askOpen ? root.askOpen = false : root.openAsk()
                }
                HeaderAction {
                    actionIcon: "summarize"
                    label: qsTr("Summary")
                    visible: !root.editMode && !root.readOnly
                    enabled: !root.busy
                    onTriggered: root.run("summarize")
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
                    visible: !root.readOnly && !root.editMode
                    enabled: root.deletionEnabled && !root.busy && !root.editMode
                    danger: root.deletePending
                    onTriggered: root.deleteRequested()
                }
                Item { Layout.fillWidth: true }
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
