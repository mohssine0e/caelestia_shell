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
    signal patchAcceptRequested(string patchId)
    signal patchDismissRequested(string patchId)
    property var pendingEdits: []
    property bool fillGapsOpen: false
    property bool fillGapsBusy: false
    property var fillGapsCards: []
    property int fillGapsIndex: 0
    property int fillGapsPendingIndex: -1
    property bool fillGapsEditing: false
    property string fillGapsText: ""
    property int reviewIndex: 0
    readonly property int reviewCount: root.pendingEdits.length
    readonly property var reviewItem: root.reviewCount > 0
        ? root.pendingEdits[Math.min(root.reviewIndex, root.reviewCount - 1)] : null
    onPendingEditsChanged: if (root.reviewIndex >= root.reviewCount) root.reviewIndex = Math.max(0, root.reviewCount - 1)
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
    property real zoomLevel: 1.0
    function zoomBy(delta): void {
        root.zoomLevel = Math.max(0.7, Math.min(1.8, Math.round((root.zoomLevel + delta) * 10) / 10));
    }
    function zoomPx(base): int {
        return Math.round(base * root.zoomLevel);
    }
    Shortcut {
        sequences: ["Ctrl+=", "Ctrl++"]
        onActivated: root.zoomBy(0.1)
    }
    Shortcut {
        sequence: "Ctrl+-"
        onActivated: root.zoomBy(-0.1)
    }
    Shortcut {
        sequence: "Ctrl+0"
        onActivated: root.zoomLevel = 1.0
    }
    property int selectionSerial: 0
    property var _selectionPending: null
    property var _selectionProcessPayload: ({})
    property string actionNote: ""
    onActionNoteChanged: {
        if (root.actionNote)
            noticeTimer.restart();
        else
            noticeTimer.stop();
    }
    property var studyCards: []
    property bool cardsBusy: false
    property int cardRevealed: -1
    property bool askOpen: false
    property string askQuestion: ""
    property string askAnswer: ""
    property string askAddition: ""
    property bool askCovered: true
    property bool askBusy: false
    property bool quizOpen: false
    property var quizCards: []
    property var quizStats: ({})
    property var quizResults: []
    property int quizIndex: 0
    property int _quizBeforeMore: 0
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
        property int badge: 0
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
            color: action.danger ? (actionMouse.containsMouse ? Qt.alpha(Colours.palette.m3error, 0.12) : "transparent")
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
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: action.badge > 0
                implicitWidth: badgeLabel.implicitWidth + 8
                implicitHeight: 15
                radius: 7
                color: Qt.alpha(Colours.palette.m3primary, action.active ? 0.32 : 0.2)
                StyledText {
                    id: badgeLabel
                    anchors.centerIn: parent
                    text: String(action.badge)
                    color: Colours.palette.m3primary
                    font: Qt.font({ family: Tokens.font.label.small.family, pixelSize: 10,
                        weight: Font.Bold })
                }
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
        if (except !== "ask")
            root.askOpen = false;
        if (except !== "quiz")
            root.quizOpen = false;
    }

    function runFillGaps(): void {
        if (root.busy) return;
        root.fillGapsOpen = true;
        root.fillGapsBusy = true;
        root.fillGapsCards = [];
        root.fillGapsIndex = 0;
        root.fillGapsEditing = false;
        root.fillGapsText = "";
        root.askOpen = false;
        root.quizOpen = false;
        root.actionNote = "";
        root.run("fill-gaps");
    }

    function currentFillGap(): string {
        if (root.fillGapsEditing)
            return root.fillGapsText;
        if (root.fillGapsCards.length === 0)
            return "";
        return String(root.fillGapsCards[root.fillGapsIndex] || "");
    }

    function acceptFillGaps(): void {
        if (root.busy) return;
        root.fillGapsPendingIndex = root.fillGapsIndex;
        const text = root.fillGapsEditing ? root.fillGapsText : currentFillGap();
        if (root.fillGapsEditing) {
            const cards = root.fillGapsCards.slice();
            cards[root.fillGapsIndex] = root.fillGapsText;
            root.fillGapsCards = cards;
            root.fillGapsEditing = false;
        }
        root.run("integrate-gaps", { gaps: text, revision: root.revision });
    }

    function dismissFillGap(): void {
        const cards = (root.fillGapsCards || []).slice();
        if (cards.length === 0) {
            root.fillGapsOpen = false;
            root.fillGapsText = "";
            root.fillGapsEditing = false;
            return;
        }
        cards.splice(root.fillGapsIndex, 1);
        root.fillGapsCards = cards;
        root.fillGapsEditing = false;
        root.fillGapsText = "";
        if (cards.length === 0) {
            root.fillGapsOpen = false;
        } else {
            if (root.fillGapsIndex >= cards.length)
                root.fillGapsIndex = cards.length - 1;
            root.fillGapsOpen = true;
        }
    }

    function nextFillGap(): void {
        if (root.fillGapsIndex + 1 < root.fillGapsCards.length) {
            root.fillGapsIndex += 1;
            root.fillGapsEditing = false;
            root.fillGapsText = "";
        }
    }

    function prevFillGap(): void {
        if (root.fillGapsIndex > 0) {
            root.fillGapsIndex -= 1;
            root.fillGapsEditing = false;
            root.fillGapsText = "";
        }
    }

    function openAsk(): void {
        root.fillGapsOpen = false;
        root.closePanels("ask");
        root.askOpen = true;
        Qt.callLater(() => askInput.forceActiveFocus());
    }

    function askLesson(): void {
        if (root.busy || !root.askQuestion.trim()) return;
        root.askBusy = true;
        root.askAnswer = "";
        root.askAddition = "";
        root.askCovered = true;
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
        root.fillGapsOpen = false;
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

    function addQuizCards(): void {
        if (!root.lessonId || root.busy) return;
        root.quizBusy = true;
        root._quizBeforeMore = root.quizCards.length;
        root.run("quiz-more");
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
            root.cardsBusy = false
            root.askBusy = false
            root.fillGapsBusy = false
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
                        if (action === "read" || action === "save" || action === "integrate-gaps") {
                root.rawMarkdown = result.content || root.rawMarkdown
                root.revision = result.revision || root.revision
                root.lessonTitle = result.lesson?.title || root.lessonTitle
                if (action === "integrate-gaps") {
                    const idx = root.fillGapsPendingIndex >= 0 ? root.fillGapsPendingIndex : root.fillGapsIndex
                    const cards = (root.fillGapsCards || []).slice()
                    if (idx >= 0 && idx < cards.length)
                        cards.splice(idx, 1)
                    root.fillGapsCards = cards
                    root.fillGapsEditing = false
                    root.fillGapsText = ""
                    if (cards.length === 0) {
                        root.fillGapsOpen = false
                    } else {
                        root.fillGapsIndex = Math.min(idx, cards.length - 1)
                        root.fillGapsOpen = true
                    }
                    root.fillGapsPendingIndex = -1
                }
                root.lessonTopic = result.lesson?.topic || root.lessonTopic
                root.relatedLessonIds = (result.lesson?.related || root.relatedLessonIds.split(", ")).join(", ")
                root._loadedLessonId = root.lessonId
                root.editMode = false
                if (action === "save" || action === "integrate-gaps") {
                    root.lessonsChanged()
                    if (action === "save")
                        root.fillGapsOpen = false
                    root.fillGapsText = ""
                }
            } else if (action === "suggest-links") {
                root.actionNote = result.message || ""
            } else if (action === "add-link") {
                root.actionNote = result.message || ""
                root.lessonsChanged()
            } else if (action === "quiz") {
                root.quizStats = result.stats || ({});
                root.quizCards = root.orderQuizCards(result.cards || []);
                root.quizIndex = 0;
                root.quizRevealed = false;
                root.quizDone = false;
                root.quizOpen = true;
            } else if (action === "quiz-more") {
                root.quizBusy = false;
                if (result.success && Array.isArray(result.cards)) {
                    root.quizCards = result.cards;
                    if (root._quizBeforeMore < root.quizCards.length)
                        root.quizIndex = root._quizBeforeMore;
                    root.quizRevealed = false;
                } else {
                    root.errorMessage = result.error || qsTr("Could not add quiz cards.");
                }
            } else if (action === "quiz-result") {
                root.quizStats = result.stats || root.quizStats;
                root.quizNote = result.message || "";
            } else if (action === "ask-lesson") {
                root.askAnswer = result.answer || ""
                root.askCovered = result.covered !== false
                root.askAddition = result.addition || ""
            } else if (action === "fill-gaps") {
                root.fillGapsBusy = false
                if (result.success) {
                    const gaps = Array.isArray(result.gaps) ? result.gaps : []
                    root.fillGapsCards = gaps
                    root.fillGapsIndex = 0
                    root.fillGapsEditing = false
                    root.fillGapsText = ""
                    if (gaps.length === 0) {
                        root.fillGapsOpen = false
                        root.actionNote = result.message || qsTr("No suggestions.")
                        noticeTimer.restart()
                    } else {
                        root.fillGapsOpen = true
                    }
                } else {
                    root.errorMessage = result.error || qsTr("Fill gaps failed.")
                }
            }
        } catch (e) {
            root.errorMessage = qsTr("The lesson backend returned an invalid response.")
        }
    }

    Timer {
        id: summaryTimer
        interval: 60
        onTriggered: { }
    }

    Timer {
        id: noticeTimer
        interval: 3000
        onTriggered: root.actionNote = ""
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
        root.actionNote = ""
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
        root.fillGapsBusy = false
        root.fillGapsOpen = false
        root.fillGapsText = ""
        root.reviewIndex = 0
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
                                font: Qt.font({ family: Tokens.font.body.medium.family, pixelSize: root.zoomPx(15),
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
                        pixelSize: root.zoomPx(15),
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
                        pixelSize: root.zoomPx(blockDelegate.modelData.level === 1 ? 22
                            : blockDelegate.modelData.level === 2 ? 15
                            : blockDelegate.modelData.level === 3 ? 14 : 13),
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
                    zoomLevel: root.zoomLevel
                    diagram: blockDelegate.modelData.diagram || ({})
                }

                // Inline Tool Card (from toolcard JSON blocks)
                ColumnLayout {
                    id: toolCardColumn
                    visible: blockDelegate.modelData.kind === "toolcard"
                    width: parent.width
                    ToolCard {
                        Layout.fillWidth: true
                        zoomLevel: root.zoomLevel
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
                                        pixelSize: root.zoomPx(10),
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
                                    fontStyle: Tokens.font.icon.size(root.zoomPx(12)).build()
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
                                    pixelSize: root.zoomPx(13)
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
                    pixelSize: root.zoomPx(13)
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

        // Link suggestions removed.

        // Fill gaps: one suggestion card at a time.
        Rectangle {
            Layout.fillWidth: true
            visible: root.fillGapsOpen && !root.editMode
            focus: root.fillGapsOpen
            onVisibleChanged: if (visible) forceActiveFocus()
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    root.dismissFillGap();
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Right) {
                    root.nextFillGap();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Left) {
                    root.prevFillGap();
                    event.accepted = true;
                }
            }
            implicitHeight: fillGapsColumn.implicitHeight + 20
            radius: Tokens.rounding.small
            color: Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3primary, 0.4)
            ColumnLayout {
                id: fillGapsColumn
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
                        text: "auto_awesome"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.size(16).build()
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Fill gaps")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                    }
                    StyledText {
                        visible: root.fillGapsCards.length > 0 && !root.fillGapsBusy
                        text: qsTr("%1 / %2").arg(root.fillGapsIndex + 1).arg(root.fillGapsCards.length)
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }
                    CompactButton {
                        visible: root.fillGapsIndex > 0 && !root.fillGapsBusy
                        text: "‹"
                        onClicked: root.prevFillGap()
                    }
                    CompactButton {
                        visible: root.fillGapsIndex + 1 < root.fillGapsCards.length && !root.fillGapsBusy
                        text: "›"
                        onClicked: root.nextFillGap()
                    }
                    CompactButton {
                        text: root.fillGapsEditing ? qsTr("Preview") : qsTr("Edit")
                        enabled: !root.fillGapsBusy && root.fillGapsCards.length > 0
                        onClicked: {
                            if (root.fillGapsEditing) {
                                const cards = root.fillGapsCards.slice();
                                cards[root.fillGapsIndex] = root.fillGapsText;
                                root.fillGapsCards = cards;
                                root.fillGapsEditing = false;
                            } else {
                                root.fillGapsText = String(root.fillGapsCards[root.fillGapsIndex] || "");
                                root.fillGapsEditing = true;
                            }
                        }
                    }
                    CompactButton {
                        text: qsTr("Dismiss")
                        enabled: !root.busy && !root.fillGapsBusy
                        onClicked: root.dismissFillGap()
                    }
                    CompactButton {
                        text: root.fillGapsBusy ? qsTr("Working…") : qsTr("Accept")
                        enabled: !root.busy && !root.fillGapsBusy && root.fillGapsCards.length > 0
                        onClicked: root.acceptFillGaps()
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.fillGapsBusy
                    spacing: 8
                    CircularIndicator {
                        Layout.alignment: Qt.AlignVCenter
                        running: root.fillGapsBusy
                        implicitSize: 16
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Finding gaps…")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Qt.font({ family: Tokens.font.body.medium.family, pixelSize: root.zoomPx(13),
                            weight: Tokens.font.body.medium.weight })
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    visible: !root.fillGapsBusy && root.fillGapsCards.length > 0
                    implicitHeight: Math.min(320, Math.max(120, fillGapsContent.implicitHeight + 16))
                    radius: Tokens.rounding.small
                    color: Colours.palette.m3surface
                    border.width: 1
                    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
                    TextEdit {
                        id: fillGapsContent
                        anchors.fill: parent
                        anchors.margins: 8
                        visible: !root.fillGapsEditing
                        text: String(root.fillGapsCards[root.fillGapsIndex] || "")
                        textFormat: TextEdit.MarkdownText
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.Wrap
                        color: Colours.palette.m3onSurface
                        font: Qt.font({ family: Tokens.font.body.medium.family, pixelSize: root.zoomPx(15),
                            weight: Tokens.font.body.medium.weight })
                    }
                    Flickable {
                        id: fillGapsEditFlick
                        anchors.fill: parent
                        anchors.margins: 8
                        visible: root.fillGapsEditing
                        contentWidth: width
                        contentHeight: fillGapsEdit.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        TextEdit {
                            id: fillGapsEdit
                            width: fillGapsEditFlick.width
                            text: root.fillGapsText
                            color: Colours.palette.m3onSurface
                            font: Qt.font({ family: Tokens.font.body.medium.family, pixelSize: root.zoomPx(15),
                                weight: Tokens.font.body.medium.weight })
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            onTextChanged: if (text !== root.fillGapsText) root.fillGapsText = text
                        }
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !root.fillGapsBusy && root.fillGapsCards.length === 0
                    text: qsTr("No suggestions.")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.Wrap
                }
            }
        }

        // Quiz panel.
        Rectangle {
            Layout.fillWidth: true
            visible: root.quizOpen
            focus: root.quizOpen
            onVisibleChanged: if (visible) forceActiveFocus()
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    root.quizOpen = false;
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Right) {
                    if (root.quizIndex + 1 < root.quizCards.length) {
                        root.quizIndex += 1;
                        root.quizRevealed = false;
                    }
                    event.accepted = true;
                } else if (event.key === Qt.Key_Left) {
                    if (root.quizIndex > 0) {
                        root.quizIndex -= 1;
                        root.quizRevealed = false;
                    }
                    event.accepted = true;
                } else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.quizRevealed = !root.quizRevealed;
                    event.accepted = true;
                }
            }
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
                        text: qsTr("(click to reveal)")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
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
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.quizCards.length > 0 && !root.quizDone
                    spacing: 8
                    CompactButton {
                        visible: root.quizIndex > 0
                        text: "‹"
                        onClicked: {
                            root.quizIndex -= 1;
                            root.quizRevealed = false;
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: quizText.implicitHeight + 16
                        radius: 6
                        color: Colours.palette.m3surface
                        border.width: 1
                        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.quizRevealed = !root.quizRevealed
                        }
                        StyledText {
                            id: quizText
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            text: root.quizRevealed
                                ? String(root.quizCard.a || "")
                                : String(root.quizCard.q || "")
                            color: root.quizRevealed ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3onSurface
                            font: root.quizRevealed ? Tokens.font.body.small : Tokens.font.label.medium
                            wrapMode: Text.Wrap
                        }
                    }
                    CompactButton {
                        visible: root.quizIndex + 1 < root.quizCards.length
                        text: "›"
                        onClicked: {
                            root.quizIndex += 1;
                            root.quizRevealed = false;
                        }
                    }
                    CompactButton {
                        visible: root.quizIndex + 1 >= root.quizCards.length
                        text: root.quizBusy ? "…" : "+"
                        enabled: !root.busy && !root.quizBusy
                        onClicked: root.addQuizCards()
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

        // Review suggestions for this lesson: readable preview with Accept / Dismiss.
        Rectangle {
            id: reviewPanel
            Layout.fillWidth: true
                                visible: root.pendingEdits.length > 0 && !root.editMode && !root.quizOpen && !root.fillGapsOpen
            implicitHeight: reviewColumn.implicitHeight + 20
            radius: Tokens.rounding.small
            color: Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3primary, 0.4)
            ColumnLayout {
                id: reviewColumn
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
                        text: "auto_awesome"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.size(16).build()
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Suggestion for this lesson")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                    }
                    StyledText {
                        visible: root.reviewCount > 0 && !root.fillGapsBusy
                        text: qsTr("%1 / %2").arg(Math.min(root.reviewIndex, root.reviewCount - 1) + 1).arg(root.reviewCount)
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.medium
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.fillGapsBusy
                    spacing: 8
                    CircularIndicator {
                        Layout.alignment: Qt.AlignVCenter
                        running: root.fillGapsBusy
                        implicitSize: 16
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Finding gaps…")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.medium
                    }
                }
                Rectangle {
                    visible: !!root.reviewItem && !root.fillGapsBusy
                    Layout.fillWidth: true
                    implicitHeight: reviewItemColumn.implicitHeight + 20
                    radius: Tokens.rounding.small
                    color: Colours.palette.m3surface
                    border.width: 1
                    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
                    ColumnLayout {
                        id: reviewItemColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            StyledText {
                                Layout.fillWidth: true
                                text: (root.reviewItem && root.reviewItem.reason) || qsTr("Suggestion")
                                color: Colours.palette.m3primary
                                font: Tokens.font.title.small
                                wrapMode: Text.Wrap
                            }
                            CompactButton {
                                text: qsTr("Dismiss")
                                enabled: !root.busy
                                onClicked: if (root.reviewItem) root.patchDismissRequested(root.reviewItem.id)
                            }
                            CompactButton {
                                text: qsTr("Accept")
                                enabled: !root.busy
                                onClicked: if (root.reviewItem) root.patchAcceptRequested(root.reviewItem.id)
                            }
                        }
                        Flickable {
                            Layout.fillWidth: true
                            visible: !!(root.reviewItem && root.reviewItem.preview)
                            implicitHeight: Math.min(360, reviewPreview.implicitHeight)
                            contentWidth: width
                            contentHeight: reviewPreview.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            StyledText {
                                id: reviewPreview
                                width: parent.width
                                text: (root.reviewItem && root.reviewItem.preview) || ""
                                                                        color: Colours.palette.m3onSurface
                                        font: Qt.font({ family: Tokens.font.body.medium.family, pixelSize: root.zoomPx(15),
                                            weight: Tokens.font.body.medium.weight })
                                        wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
        }

        // Study cards: shown at the bottom, above the toolbar.
        Rectangle {
            id: cardsPanel
            Layout.fillWidth: true
            visible: false
            implicitHeight: 0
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

        // Ask panel: shown at the bottom, above the toolbar.
        Rectangle {
            id: askPanel
            Layout.fillWidth: true
            visible: root.askOpen && !root.editMode && !root.quizOpen && !root.fillGapsOpen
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
                    TextEdit {
                        id: askAnswerText
                        width: parent.width
                        text: root.askAnswer
                        textFormat: TextEdit.MarkdownText
                        readOnly: true
                        selectByMouse: true
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.body.small
                        wrapMode: TextEdit.Wrap
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: !!root.askAddition
                    spacing: 6
                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("This answer adds new information not in the lesson.")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                        wrapMode: Text.Wrap
                    }
                    CompactButton {
                        text: qsTr("Add to lesson")
                        enabled: !root.busy
                        onClicked: {
                            root.run("integrate-gaps", { gaps: root.askAddition, revision: root.revision });
                            root.askAddition = "";
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: !!root.askAnswer
                    spacing: 6
                    CompactButton {
                        text: qsTr("Use as lesson content")
                        enabled: !root.busy
                        onClicked: {
                            root.editorArea.text = root.askAnswer;
                            root.editMode = true;
                            root.askOpen = false;
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: askInput.height + 12
                        radius: 7
                        color: Colours.palette.m3surface
                        border.width: 1
                        border.color: askInput.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.55)
                        TextEdit {
                            id: askInput
                            x: 9
                            y: 6
                            width: parent.width - 18
                            height: Math.min(54, Math.max(18, contentHeight))
                            text: root.askQuestion
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.body.small
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            clip: true
                            onTextChanged: if (root.askQuestion !== text) root.askQuestion = text
                            Keys.onPressed: event => {
                                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                        && !(event.modifiers & Qt.ShiftModifier)) {
                                    root.askLesson();
                                    event.accepted = true;
                                }
                            }
                        }
                        StyledText {
                            x: 9
                            y: 6
                            visible: !askInput.text && !askInput.activeFocus
                            text: qsTr("Ask about this topic…")
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.body.small
                        }
                    }
                    CompactButton {
                        Layout.alignment: Qt.AlignBottom
                        text: root.askBusy ? qsTr("Thinking…") : qsTr("Ask")
                        enabled: !root.busy && root.askQuestion.trim().length > 0
                        onClicked: root.askLesson()
                    }
                    CompactButton {
                        Layout.alignment: Qt.AlignBottom
                        type: ButtonBase.Text
                        text: qsTr("Close")
                        onClicked: root.askOpen = false
                    }
                }
            }
        }

        // Message card at the bottom: errors and action feedback.
        Rectangle {
            id: noticeCard
            Layout.fillWidth: true
            visible: !!root.errorMessage || !!root.actionNote
            implicitHeight: noticeColumn.implicitHeight + 16
            radius: Tokens.rounding.small
            color: root.errorMessage ? Qt.alpha(Colours.palette.m3error, 0.12) : Colours.palette.m3surfaceContainerLow
            border.width: 1
            border.color: root.errorMessage ? Qt.alpha(Colours.palette.m3error, 0.5) : Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
            ColumnLayout {
                id: noticeColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 4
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
                    actionIcon: "auto_awesome"
                    label: qsTr("Fill gaps")
                    visible: !root.editMode && !root.readOnly
                    enabled: !root.busy
                    running: root.fillGapsBusy
                    badge: root.pendingEdits.length
                    active: root.fillGapsBusy || root.pendingEdits.length > 0
                    onTriggered: root.runFillGaps()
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
