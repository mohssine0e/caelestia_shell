pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root
    focus: true

    signal closeRequested
    signal moveRequested

    property var lessons: []
    property var captures: []
    property var pendingEdits: []
    property string selectedTopic: ""
    property string selectedLessonId: ""
    property string selectedSection: ""
    property string query: ""
    property string pendingDeleteLessonId: ""
    property string pendingDeleteTopic: ""
    property string errorMessage: ""
    property bool editorOpen: false
    property string editorError: ""
    property bool inboxOpen: false
    property var request: ({})
    property bool reloadQueued: false
    property string tidyCaptureId: ""
    property var duplicateGroups: []
    property string inboxNotice: ""
    property bool recording: false
    property bool transcribing: false
    property string _voiceOutput: ""
    property string _voiceError: ""
    property string _voiceStartError: ""

    readonly property var topics: {
        const names = [];
        for (const item of root.lessons)
            if (!names.includes(item.topic))
                names.push(item.topic);
        return names;
    }
    readonly property var topicLessons: root.lessons.filter(item => item.topic === root.selectedTopic)
    readonly property var selectedLesson: root.lessons.find(item => item.id === root.selectedLessonId) || null
    readonly property var visibleTopics: root.topics.filter(topic => {
        const q = root.query.trim().toLowerCase();
        return !q || topic.toLowerCase().includes(q) || root.lessons.some(item => item.topic === topic && (item.title.toLowerCase().includes(q) || item.subconcept.toLowerCase().includes(q)));
    })

    property var searchResults: []
    property string searchQuery: ""
    property bool searchRunning: false
    readonly property bool searching: root.searchQuery.length >= 2

    readonly property var unseenByTopic: ({})

    function runSearch(): void {
        const value = root.query.trim();
        root.searchQuery = value;
        if (value.length < 2) {
            root.searchResults = [];
            root.searchRunning = false;
            return;
        }
        if (searchProcess.running)
            searchProcess.running = false;
        Qt.callLater(() => {
            if (root.searchQuery.length >= 2)
                searchProcess.running = true;
        });
    }

    function openSearchResult(result): void {
        if (String(result.lesson_id || "").startsWith("capture:")) {
            root.query = "";
            root.inboxOpen = true;
            return;
        }
        root.selectTopic(result.topic);
        root.openLesson(result.lesson_id, result.section || "");
        root.query = "";
    }

    onQueryChanged: searchDebounce.restart()

    function topicIcon(topic): string {
        const name = String(topic || "").toLowerCase();
        if (name.includes("java"))
            return String.fromCodePoint(0xe738);
        if (name.includes("spring"))
            return String.fromCodePoint(0xe8ac);
        if (name.includes("kubernetes") || name.includes("k8s"))
            return String.fromCodePoint(0xf10fe);
        if (name.includes("linux"))
            return String.fromCodePoint(0xf31a);
        if (name.includes("github"))
            return String.fromCodePoint(0xe7e9);
        if (name.includes("http"))
            return String.fromCodePoint(0xeb01);
        if (name.includes("embarqu") || name.includes("embed"))
            return String.fromCodePoint(0xf061a);
        return String.fromCodePoint(0xf024b);
    }

    function selectTopic(topic, preserveInput): void {
        root.selectedTopic = topic;
        root.selectedLessonId = "";
        root.selectedSection = "";
        if (!preserveInput)
            root.errorMessage = "";
    }

    function openEditor(): void {
        root.editorOpen = true;
        root.editorError = "";
        manualBody.text = "";
        Qt.callLater(() => manualBody.forceActiveFocus());
    }

    function closeEditor(): void {
        if (indexProcess.running || root.transcribing)
            return;
        if (root.recording) {
            root.recording = false;
            cancelVoiceProc.running = true;
        }
        root.editorOpen = false;
        root.editorError = "";
    }

    function toggleRecord(): void {
        if (root.transcribing || startVoiceProc.running || stopVoiceProc.running)
            return;
        root.editorError = "";
        if (root.recording) {
            root._voiceOutput = "";
            root._voiceError = "";
            root.transcribing = true;
            stopVoiceProc.running = true;
            return;
        }
        root._voiceStartError = "";
        startVoiceProc.running = true;
    }

    function insertVoiceText(value): void {
        const text = String(value || "").trim();
        if (!text)
            return;
        const current = String(manualBody.text || "").replace(/\u2029/g, "\n").trimEnd();
        manualBody.text = current ? current + "\n\n" + text : text;
        manualBody.cursorPosition = manualBody.length;
        manualBody.forceActiveFocus();
    }

    function submitCapture(): void {
        if (indexProcess.running || root.recording || root.transcribing)
            return;
        const content = manualBody.text.trim();
        if (!content) {
            root.editorError = qsTr("Write or paste the note content first.");
            manualBody.forceActiveFocus();
            return;
        }
        root.editorError = "";
        root.run("capture", { text: content });
    }

    function organizeCapture(captureId): void {
        root.run("organize", { capture_id: captureId });
    }

    function acceptPatch(patchId): void {
        root.run("accept", { patch_id: patchId });
    }

    function dismissPatch(patchId): void {
        root.run("dismiss", { patch_id: patchId });
    }

    function findDuplicates(): void {
        if (indexProcess.running)
            return;
        root.duplicateGroups = [];
        root.inboxNotice = "";
        root.run("duplicates");
    }

    function mergeCaptures(ids): void {
        if (indexProcess.running)
            return;
        root.run("merge", { capture_ids: ids });
    }

    function openLesson(id, section = ""): void {
        root.selectedSection = section;
        root.selectedLessonId = id;
    }

    function requestDeleteLesson(): void {
        if (!root.selectedLesson || root.selectedLesson.read_only || indexProcess.running)
            return;
        const id = root.selectedLessonId;
        if (root.pendingDeleteLessonId === id) {
            deleteTimer.stop();
            root.pendingDeleteLessonId = "";
            root.run("delete-lesson", {
                id: id
            });
        } else {
            root.pendingDeleteTopic = "";
            root.pendingDeleteLessonId = id;
            deleteTimer.restart();
        }
    }

    function requestDeleteTopic(): void {
        if (!root.selectedTopic || root.topicLessons.some(item => item.read_only) || indexProcess.running)
            return;
        const topic = root.selectedTopic;
        if (root.pendingDeleteTopic === topic) {
            deleteTimer.stop();
            root.pendingDeleteTopic = "";
            root.run("delete-topic", {
                topic: topic
            });
        } else {
            root.pendingDeleteLessonId = "";
            root.pendingDeleteTopic = topic;
            deleteTimer.restart();
        }
    }

    function run(action, payload = ({})): void {
        if (indexProcess.running) {
            root.reloadQueued = true;
            return;
        }
        root.errorMessage = "";
        root.request = Object.assign({
            action: action
        }, payload);
        indexProcess.command = ["python3", Quickshell.shellPath("scripts/notes_files.py"), action];
        indexProcess.stdinEnabled = true;
        indexProcess.running = true;
    }

    function finish(text): void {
        try {
            const result = JSON.parse(text);
            const action = root.request.action;
            if (!result.success) {
                if (action === "capture") {
                    root.editorError = result.error || qsTr("The note could not be saved.");
                } else {
                    root.errorMessage = result.error || qsTr("The lesson action failed.");
                }
                return;
            }
            if (action === "list") {
                if (Array.isArray(result.lessons))
                    root.lessons = result.lessons;
                root.captures = Array.isArray(result.captures) ? result.captures : [];
                root.pendingEdits = Array.isArray(result.pending) ? result.pending : [];
                if (!root.selectedTopic || !root.topics.includes(root.selectedTopic))
                    root.selectTopic(root.visibleTopics[0] || root.topics[0] || "");
                else if (root.selectedLessonId && !root.selectedLesson)
                    root.selectedLessonId = "";
            } else if (action === "capture") {
                root.editorOpen = false;
                root.editorError = "";
                root.tidyCaptureId = result.capture?.id || "";
                root.reloadQueued = true;
            } else if (action === "tidy") {
                root.inboxNotice = result.message || "";
                root.reloadQueued = true;
            } else if (action === "duplicates") {
                root.duplicateGroups = Array.isArray(result.groups) ? result.groups : [];
                root.inboxNotice = result.message || "";
            } else if (action === "merge") {
                root.duplicateGroups = [];
                root.inboxNotice = result.message || "";
                root.reloadQueued = true;
            } else if (action === "delete-lesson" || action === "delete-topic") {
                root.pendingDeleteLessonId = "";
                root.pendingDeleteTopic = "";
                root.selectedLessonId = "";
                root.reloadQueued = true;
            } else if (action === "organize" || action === "accept" || action === "dismiss") {
                root.reloadQueued = true;
            }
        } catch (error) {
            root.errorMessage = qsTr("The lesson index returned an invalid response.");
        }
    }

    Process {
        id: indexProcess
        stdinEnabled: true
        onStarted: {
            write(JSON.stringify(root.request) + "\n");
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: root.finish(text)
        }
        onExited: {
            stdinEnabled = true;
            if (root.tidyCaptureId) {
                const captureId = root.tidyCaptureId;
                root.tidyCaptureId = "";
                root.reloadQueued = false;
                root.run("tidy", { capture_id: captureId });
                return;
            }
            if (root.reloadQueued) {
                root.reloadQueued = false;
                Qt.callLater(() => root.run("list"));
            }
        }
    }

    Process {
        id: startVoiceProc
        command: ["bash", Quickshell.shellPath("scripts/notes_voice.sh"), "start"]
        stderr: SplitParser {
            onRead: data => root._voiceStartError += data
        }
        onExited: exitCode => {
            if (exitCode === 0) {
                root.recording = true;
                root.editorError = "";
            } else {
                root.recording = false;
                root.editorError = root._voiceStartError.trim() || qsTr("Microphone unavailable.");
            }
            root._voiceStartError = "";
        }
    }

    Process {
        id: stopVoiceProc
        command: ["bash", Quickshell.shellPath("scripts/notes_voice.sh"), "stop"]
        stdout: SplitParser {
            onRead: data => root._voiceOutput += data
        }
        stderr: SplitParser {
            onRead: data => root._voiceError += data
        }
        onExited: exitCode => {
            root.transcribing = false;
            root.recording = false;
            if (exitCode === 0 && root._voiceOutput.trim()) {
                root.insertVoiceText(root._voiceOutput);
                root.editorError = "";
            } else {
                root.editorError = root._voiceError.trim() || qsTr("No speech was written. Try again.");
            }
            root._voiceOutput = "";
            root._voiceError = "";
        }
    }

    Process {
        id: cancelVoiceProc
        command: ["bash", Quickshell.shellPath("scripts/notes_voice.sh"), "cancel"]
    }

    Process {
        id: searchProcess
        stdinEnabled: true
        command: ["python3", Quickshell.shellPath("scripts/notes_files.py"), "search"]
        onStarted: {
            write(JSON.stringify({
                query: root.searchQuery,
                limit: 40
            }) + "\n");
            stdinEnabled = false;
            root.searchRunning = true;
        }
        onExited: stdinEnabled = true
        stdout: StdioCollector {
            onStreamFinished: {
                root.searchRunning = false;
                try {
                    const result = JSON.parse(text);
                    if (result.success)
                        root.searchResults = result.results || [];
                } catch (error) {
                    root.searchResults = [];
                }
            }
        }
    }

    Timer {
        id: searchDebounce
        interval: 220
        onTriggered: root.runSearch()
    }

    Component.onCompleted: root.run("list")
    Timer {
        interval: 15000
        repeat: true
        running: root.visible
        onTriggered: root.run("list")
    }
    Timer {
        id: deleteTimer
        interval: 4000
        onTriggered: {
            root.pendingDeleteLessonId = "";
            root.pendingDeleteTopic = "";
        }
    }
    onSelectedTopicChanged: {
        root.pendingDeleteTopic = "";
        root.pendingDeleteLessonId = "";
    }
    onSelectedLessonIdChanged: root.pendingDeleteLessonId = ""
    onVisibleChanged: {
        if (visible) {
            if (root.recording) {
                root.recording = false;
                cancelVoiceProc.running = true;
            }
            root.transcribing = false;
            root.editorOpen = false;
            root.inboxOpen = false;
            root.duplicateGroups = [];
            root.inboxNotice = "";
            root.run("list");
            root.forceActiveFocus();
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Tokens.rounding.medium
        color: Colours.palette.m3surface
        border.width: 1
        border.color: Colours.palette.m3outlineVariant

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 1
            anchors.rightMargin: 1
            anchors.topMargin: 1
            height: header.height + lessonBar.height - 1
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surfaceContainerLow
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)
            }
        }

        Item {
            id: header
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 44
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onPressed: root.moveRequested()
            }
            RowLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 44
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 8

                Item {
                    id: topicStrip
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Flickable {
                        id: topicsScroll
                        anchors.fill: parent
                        contentWidth: topicRow.implicitWidth
                        contentHeight: height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Row {
                            id: topicRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6
                            Repeater {
                                model: root.visibleTopics
                                delegate: Rectangle {
                                    id: topicPill
                                    required property var modelData
                                    implicitWidth: topicPillContent.implicitWidth + 18
                                    implicitHeight: 27
                                    radius: 7
                                    color: root.selectedTopic === modelData ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerLow
                                    border.width: 1
                                    border.color: root.selectedTopic === modelData ? Qt.alpha(Colours.palette.m3primary, 0.7) : Qt.alpha(Colours.palette.m3outlineVariant, 0.65)
                                    Row {
                                        id: topicPillContent
                                        anchors.centerIn: parent
                                        spacing: 5
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.topicIcon(topicPill.modelData)
                                            color: root.selectedTopic === topicPill.modelData ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                            font: Qt.font({ family: "JetBrainsMono Nerd Font", pixelSize: 13 })
                                        }
                                        StyledText {
                                            id: topicLabel
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: topicPill.modelData
                                            color: root.selectedTopic === topicPill.modelData ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                            font: Tokens.font.label.small
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.selectTopic(topicPill.modelData)
                                    }
                                    Rectangle {
                                        width: 5
                                        height: 5
                                        radius: 2.5
                                        color: Colours.palette.m3primary
                                        visible: (root.unseenByTopic[topicPill.modelData] || 0) > 0
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.topMargin: 3
                                        anchors.rightMargin: 4
                                    }
                                }
                            }
                        }
                    }
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 16
                        z: 1
                        visible: topicsScroll.contentX > 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop {
                                position: 0
                                color: Colours.palette.m3surfaceContainerLow
                            }
                            GradientStop {
                                position: 1
                                color: "transparent"
                            }
                        }
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 16
                        z: 1
                        visible: topicsScroll.contentX < topicsScroll.contentWidth - topicsScroll.width - 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop {
                                position: 0
                                color: "transparent"
                            }
                            GradientStop {
                                position: 1
                                color: Colours.palette.m3surfaceContainerLow
                            }
                        }
                    }
                }
                IconButton {
                    icon: "note_add"
                    type: ButtonBase.Text
                    font: Tokens.font.icon.small
                    onClicked: root.openEditor()
                }
                Item {
                    implicitWidth: 34
                    implicitHeight: 34
                    IconButton {
                        anchors.centerIn: parent
                        icon: "inbox"
                        type: ButtonBase.Text
                        font: Tokens.font.icon.small
                        onClicked: {
                            root.inboxOpen = true;
                            root.duplicateGroups = [];
                            root.inboxNotice = "";
                            root.run("list");
                        }
                    }
                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: Colours.palette.m3primary
                        visible: root.captures.length > 0 || root.pendingEdits.length > 0
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 5
                        anchors.rightMargin: 4
                    }
                }
                Rectangle {
                    id: searchInput
                    Layout.preferredWidth: 150
                    Layout.preferredHeight: 31
                    radius: 7
                    color: Colours.palette.m3surface
                    border.width: 1
                    border.color: searchText.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.55)
                    TextInput {
                        id: searchText
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.topMargin: 4
                        anchors.bottomMargin: 4
                        text: root.query
                        verticalAlignment: TextInput.AlignVCenter
                        color: Colours.palette.m3onSurface
                        font: Qt.font({
                            family: Tokens.font.body.small.family,
                            pixelSize: 13,
                            weight: Tokens.font.body.small.weight
                        })
                        selectByMouse: true
                        clip: true
                        onTextEdited: root.query = text
                    }
                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5
                        visible: !searchText.text && !searchText.activeFocus
                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "search"
                            color: Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.small
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Search…")
                            color: Colours.palette.m3onSurfaceVariant
                            font: Qt.font({
                                family: Tokens.font.body.small.family,
                                pixelSize: 13,
                                weight: Tokens.font.body.small.weight
                            })
                        }
                    }
                    StyledText {
                        id: searchHint
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: "/"
                        visible: !searchText.activeFocus && !searchText.text
                        color: Colours.palette.m3outline
                        font: Qt.font({
                            family: Tokens.font.label.small.family,
                            pixelSize: 10,
                            weight: Tokens.font.label.small.weight
                        })
                    }
                }
            }
        }

        Item {
            id: lessonBar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: header.bottom
            height: 35
            Flickable {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                contentWidth: lessonRow.implicitWidth
                contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Row {
                    id: lessonRow
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 5
                    Rectangle {
                        implicitWidth: indexLabel.implicitWidth + 18
                        implicitHeight: 25
                        radius: 6
                        color: !root.selectedLessonId ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHigh
                        StyledText {
                            id: indexLabel
                            anchors.centerIn: parent
                            text: qsTr("Index")
                            color: !root.selectedLessonId ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.selectedLessonId = "";
                                root.selectedSection = "";
                            }
                        }
                    }
                    Repeater {
                        model: root.topicLessons
                        delegate: Rectangle {
                            id: lessonPill
                            required property var modelData
                            implicitWidth: lessonLabel.implicitWidth + 18
                            implicitHeight: 25
                            radius: 6
                            color: root.selectedLessonId === modelData.id ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHigh
                            StyledText {
                                id: lessonLabel
                                anchors.centerIn: parent
                                text: lessonPill.modelData.subconcept
                                color: root.selectedLessonId === lessonPill.modelData.id ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openLesson(lessonPill.modelData.id)
                            }
                            Rectangle {
                                width: 5
                                height: 5
                                radius: 2.5
                                color: Colours.palette.m3primary
                                visible: !!lessonPill.modelData.unseen
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.topMargin: 2
                                anchors.rightMargin: 3
                            }
                        }
                    }
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Colours.palette.m3outlineVariant
            }
        }

        MarkdownLessonView {
            id: lessonView
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: lessonBar.bottom
            anchors.bottom: parent.bottom
            visible: !!root.selectedLesson && !root.searching && !root.inboxOpen && !root.editorOpen
            lessonId: root.selectedLessonId
            targetHeading: root.selectedSection
            filePath: root.selectedLesson?.path || ""
            readOnly: root.selectedLesson?.read_only || false
            deletePending: root.pendingDeleteLessonId === root.selectedLessonId
            deletionEnabled: !indexProcess.running
            allTopics: root.topics.filter(topic => root.lessons.some(item => item.topic === topic && !item.read_only))
            allLessons: root.lessons
            onLessonsChanged: root.run("list")
            onDeleteRequested: root.requestDeleteLesson()
            onRelatedRequested: (relatedId, topic) => {
                if (topic)
                    root.selectTopic(topic, true);
                if (relatedId)
                    root.openLesson(relatedId);
            }
        }
        Flickable {
            id: topicIndex
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: lessonBar.bottom
            anchors.bottom: parent.bottom
            anchors.margins: 8
            visible: !!root.selectedTopic && !root.selectedLesson && !root.searching && !root.inboxOpen && !root.editorOpen
            contentWidth: width
            contentHeight: indexColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            StyledScrollBar.vertical: StyledScrollBar {
                flickable: topicIndex
            }
            Column {
                id: indexColumn
                width: topicIndex.width
                spacing: 3
                RowLayout {
                    width: parent.width
                    spacing: 8
                    height: 28
                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "account_tree"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.small
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: root.selectedTopic
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                        elide: Text.ElideRight
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignVCenter
                        text: qsTr("· %1 lessons").arg(root.topicLessons.length)
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }
                    TextButton {
                        visible: root.topicLessons.length > 0 && !root.topicLessons.some(item => item.read_only)
                        enabled: !indexProcess.running
                        text: root.pendingDeleteTopic === root.selectedTopic ? qsTr("Confirm delete") : qsTr("Delete concept")
                        type: TextButton.Text
                        font: Tokens.font.label.small
                        horizontalPadding: 6
                        verticalPadding: 3
                        label.color: root.pendingDeleteTopic === root.selectedTopic ? Colours.palette.m3error : Colours.palette.m3primary
                        onClicked: root.requestDeleteTopic()
                    }
                }
                Repeater {
                    model: root.topicLessons
                    delegate: Item {
                        id: lessonBranch
                        required property var modelData
                        width: indexColumn.width
                        implicitHeight: branchContent.implicitHeight
                        Rectangle {
                            x: 13
                            width: 1
                            height: parent.height
                            color: Qt.alpha(Colours.palette.m3outlineVariant, 0.75)
                        }
                        Column {
                            id: branchContent
                            width: parent.width
                            spacing: 0
                            Rectangle {
                                id: branchRow
                                readonly property bool selected: root.selectedLessonId === lessonBranch.modelData.id
                                width: parent.width
                                height: Math.max(32, lessonTitle.implicitHeight + 8)
                                radius: Tokens.rounding.small
                                color: branchRow.selected ? Qt.alpha(Colours.palette.m3primary, 0.14)
                                    : branchHover.hovered ? Colours.palette.m3surfaceContainerHigh : "transparent"
                                Behavior on color { ColorAnimation { duration: 120 } }
                                HoverHandler { id: branchHover }
                                Rectangle {
                                    x: 13
                                    y: parent.height / 2
                                    width: 13
                                    height: 1
                                    color: Colours.palette.m3outlineVariant
                                }
                                Rectangle {
                                    x: 25
                                    y: (parent.height - height) / 2
                                    width: 7
                                    height: 7
                                    radius: 3.5
                                    color: Colours.palette.m3primary
                                }
                                StyledText {
                                    id: lessonTitle
                                    x: 40
                                    width: parent.width - 48
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: lessonBranch.modelData.subconcept
                                    color: Colours.palette.m3onSurface
                                    font: Tokens.font.label.medium
                                    wrapMode: Text.Wrap
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openLesson(lessonBranch.modelData.id)
                                }
                            }
                            Repeater {
                                model: lessonBranch.modelData.sections || []
                                delegate: Rectangle {
                                    id: sectionNode
                                    required property var modelData
                                    readonly property int indent: Math.min(2, Math.max(0, modelData.level - 2)) * 14
                                    readonly property bool selected: root.selectedLessonId === lessonBranch.modelData.id && root.selectedSection === modelData.title
                                    width: branchContent.width
                                    height: Math.max(25, sectionLabel.implicitHeight + 4)
                                    radius: Tokens.rounding.small
                                    color: sectionNode.selected ? Qt.alpha(Colours.palette.m3primary, 0.12)
                                        : sectionHover.hovered ? Colours.palette.m3surfaceContainerHigh : "transparent"
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                    HoverHandler { id: sectionHover }
                                    Rectangle {
                                        x: 13
                                        y: sectionNode.height / 2
                                        width: 26 + sectionNode.indent
                                        height: 1
                                        color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)
                                    }
                                    StyledText {
                                        id: sectionLabel
                                        x: 45 + sectionNode.indent
                                        width: parent.width - 52 - sectionNode.indent
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: sectionNode.modelData.title
                                        color: Colours.palette.m3onSurfaceVariant
                                        font: Tokens.font.body.small
                                        wrapMode: Text.Wrap
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.openLesson(lessonBranch.modelData.id, sectionNode.modelData.title)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        Flickable {
            id: searchResultsView
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: lessonBar.bottom
            anchors.bottom: parent.bottom
            anchors.margins: 8
            visible: root.searching && !root.inboxOpen && !root.editorOpen
            contentWidth: width
            contentHeight: resultsColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            StyledScrollBar.vertical: StyledScrollBar {
                flickable: searchResultsView
            }
            Column {
                id: resultsColumn
                width: parent.width
                spacing: 6
                StyledText {
                    text: root.searchRunning ? Tr.tr("Searching…") : (root.searchResults.length === 0 ? Tr.tr("No match in lesson content.") : Tr.tr("%1 match(es)").arg(root.searchResults.length))
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }
                Repeater {
                    model: root.searchResults
                    delegate: Rectangle {
                        required property var modelData
                        width: resultsColumn.width
                        implicitHeight: resultColumn.implicitHeight + 14
                        radius: 7
                        color: resultHover.hovered ? Colours.palette.m3surfaceContainerHigh : Colours.palette.m3surfaceContainerLow
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: 120 } }
                        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)
                        HoverHandler { id: resultHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openSearchResult(modelData)
                        }
                        Column {
                            id: resultColumn
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: 8
                            spacing: 2
                            StyledText {
                                width: parent.width
                                text: modelData.topic + " · " + modelData.subconcept + (modelData.section ? " — " + modelData.section : "")
                                color: Colours.palette.m3primary
                                font: Tokens.font.label.small
                                elide: Text.ElideRight
                            }
                            StyledText {
                                width: parent.width
                                text: modelData.snippet
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.body.small
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
        }

        StyledText {
            anchors.centerIn: parent
            visible: !root.selectedTopic && !root.errorMessage && !root.searching && !root.inboxOpen && !root.editorOpen
            text: Tr.tr("Add a note to your inbox.")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.medium
        }
        StyledText {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 12
            visible: !!root.errorMessage
            text: root.errorMessage
            color: Colours.palette.m3error
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        // Capture editor: saves a Markdown note to the inbox.
        Rectangle {
            id: manualEditor
            anchors.fill: parent
            z: 10
            visible: root.editorOpen
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surface
            opacity: root.editorOpen ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "note_add"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.small
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: qsTr("New note")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                    }
                    TextButton {
                        text: root.recording ? qsTr("Stop and write") : (root.transcribing ? qsTr("Writing…") : qsTr("Record"))
                        type: root.recording ? ButtonBase.Tonal : ButtonBase.Text
                        font: Tokens.font.label.small
                        horizontalPadding: 8
                        verticalPadding: 4
                        enabled: !indexProcess.running && !root.transcribing && !startVoiceProc.running && !stopVoiceProc.running
                        onClicked: root.toggleRecord()
                    }
                    TextButton {
                        text: qsTr("Cancel")
                        type: ButtonBase.Text
                        font: Tokens.font.label.small
                        horizontalPadding: 8
                        verticalPadding: 4
                        enabled: !indexProcess.running && !root.transcribing
                        onClicked: root.closeEditor()
                    }
                    TextButton {
                        text: indexProcess.running ? qsTr("Saving…") : qsTr("Save to inbox")
                        type: ButtonBase.Tonal
                        font: Tokens.font.label.small
                        horizontalPadding: 8
                        verticalPadding: 4
                        enabled: !indexProcess.running && !root.recording && !root.transcribing
                        onClicked: root.submitCapture()
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 7
                    color: Colours.palette.m3surfaceContainerLow
                    border.width: 1
                    border.color: manualBody.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
                    TextArea {
                        id: manualBody
                        anchors.fill: parent
                        anchors.margins: 2
                        padding: 9
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        color: Colours.palette.m3onSurface
                        placeholderText: qsTr("Paste or write your note in Markdown…")
                        font: Tokens.font.body.small
                        background: null
                        enabled: !indexProcess.running
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: root.recording || root.transcribing
                    text: root.recording ? qsTr("Recording… Press Stop and write when you are done.") : qsTr("Writing your speech to text…")
                    color: root.recording ? Colours.palette.m3error : Colours.palette.m3primary
                    font: Tokens.font.label.small
                    wrapMode: Text.Wrap
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !!root.editorError
                    text: root.editorError
                    color: Colours.palette.m3error
                    font: Tokens.font.label.small
                    wrapMode: Text.Wrap
                }
                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("The note goes to the Inbox. Organize it there to review and save changes to your lessons.")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                    wrapMode: Text.WordWrap
                }
            }
        }

        // Inbox: captures and pending edits for review.
        Rectangle {
            id: inboxPanel
            anchors.fill: parent
            z: 10
            visible: root.inboxOpen
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surface
            opacity: root.inboxOpen ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "inbox"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.small
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: qsTr("Inbox")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                    }
                    StyledText {
                        visible: indexProcess.running
                        text: qsTr("Working…")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }
                    TextButton {
                        text: qsTr("Close")
                        type: ButtonBase.Text
                        font: Tokens.font.label.small
                        horizontalPadding: 8
                        verticalPadding: 4
                        enabled: !indexProcess.running
                        onClicked: {
                            root.inboxOpen = false;
                            root.duplicateGroups = [];
                            root.inboxNotice = "";
                        }
                    }
                }
                Flickable {
                    id: inboxScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: inboxColumn.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    StyledScrollBar.vertical: StyledScrollBar {
                        flickable: inboxScroll
                    }
                    ColumnLayout {
                        id: inboxColumn
                        width: parent.width
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            visible: root.pendingEdits.length > 0
                            text: qsTr("Edits to review")
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                        Repeater {
                            model: root.pendingEdits
                            delegate: Rectangle {
                                id: patchCard
                                required property var modelData
                                readonly property var diffLines: String(modelData.diff || "").split("\n")
                                Layout.fillWidth: true
                                implicitHeight: patchColumn.implicitHeight + 16
                                radius: Tokens.rounding.small
                                color: Colours.palette.m3surfaceContainerLow
                                border.width: 1
                                border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.65)
                                ColumnLayout {
                                    id: patchColumn
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 8
                                    spacing: 5
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: (patchCard.modelData.title || patchCard.modelData.target || "")
                                            + (patchCard.modelData.reason ? " · " + patchCard.modelData.reason : "")
                                        color: Colours.palette.m3primary
                                        font: Tokens.font.label.small
                                        wrapMode: Text.Wrap
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: patchDiffColumn.implicitHeight + 8
                                        radius: Tokens.rounding.small
                                        color: Colours.palette.m3surface
                                        Column {
                                            id: patchDiffColumn
                                            x: 6
                                            y: 4
                                            width: parent.width - 12
                                            spacing: 1
                                            Repeater {
                                                model: patchCard.diffLines
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    width: patchDiffColumn.width
                                                    implicitHeight: patchLine.implicitHeight + 2
                                                    color: modelData.startsWith("+") ? Qt.alpha(Colours.palette.m3primary, 0.14)
                                                        : (modelData.startsWith("-") ? Qt.alpha(Colours.palette.m3error, 0.14) : "transparent")
                                                    StyledText {
                                                        id: patchLine
                                                        x: 3
                                                        width: parent.width - 6
                                                        text: modelData.length > 0 ? modelData : " "
                                                        color: modelData.startsWith("-") ? Colours.palette.m3error : Colours.palette.m3onSurface
                                                        font: Tokens.font.mono.small
                                                        wrapMode: Text.Wrap
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Item { Layout.fillWidth: true }
                                        TextButton {
                                            text: qsTr("Dismiss")
                                            type: ButtonBase.Text
                                            font: Tokens.font.label.small
                                            horizontalPadding: 7
                                            verticalPadding: 3
                                            enabled: !indexProcess.running
                                            onClicked: root.dismissPatch(patchCard.modelData.id)
                                        }
                                        TextButton {
                                            text: qsTr("Accept")
                                            type: ButtonBase.Tonal
                                            font: Tokens.font.label.small
                                            horizontalPadding: 7
                                            verticalPadding: 3
                                            enabled: !indexProcess.running
                                            onClicked: root.acceptPatch(patchCard.modelData.id)
                                        }
                                    }
                                }
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: !!root.inboxNotice
                            text: root.inboxNotice
                            color: Colours.palette.m3primary
                            font: Tokens.font.label.small
                            wrapMode: Text.Wrap
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: root.captures.length > 1
                            spacing: 8
                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Captures")
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                            }
                            TextButton {
                                text: qsTr("Find duplicates")
                                type: ButtonBase.Text
                                font: Tokens.font.label.small
                                horizontalPadding: 8
                                verticalPadding: 4
                                enabled: !indexProcess.running
                                onClicked: root.findDuplicates()
                            }
                        }
                        Repeater {
                            model: root.duplicateGroups
                            delegate: Rectangle {
                                id: duplicateCard
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: duplicateColumn.implicitHeight + 16
                                radius: Tokens.rounding.small
                                color: Colours.palette.m3surfaceContainerLow
                                border.width: 1
                                border.color: Qt.alpha(Colours.palette.m3primary, 0.5)
                                ColumnLayout {
                                    id: duplicateColumn
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 8
                                    spacing: 4
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: (duplicateCard.modelData.title || qsTr("Merge captures"))
                                            + (duplicateCard.modelData.reason ? " · " + duplicateCard.modelData.reason : "")
                                        color: Colours.palette.m3primary
                                        font: Tokens.font.label.small
                                        wrapMode: Text.Wrap
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: qsTr("Merge %1 captures into one note").arg((duplicateCard.modelData.capture_ids || []).length)
                                        color: Colours.palette.m3onSurfaceVariant
                                        font: Tokens.font.label.small
                                        wrapMode: Text.Wrap
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Item { Layout.fillWidth: true }
                                        TextButton {
                                            text: qsTr("Merge")
                                            type: ButtonBase.Tonal
                                            font: Tokens.font.label.small
                                            horizontalPadding: 7
                                            verticalPadding: 3
                                            enabled: !indexProcess.running
                                            onClicked: root.mergeCaptures(duplicateCard.modelData.capture_ids || [])
                                        }
                                    }
                                }
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: root.captures.length <= 1
                            text: qsTr("Captures")
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                        Repeater {
                            model: root.captures
                            delegate: Rectangle {
                                id: captureCard
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: captureRow.implicitHeight + 16
                                radius: Tokens.rounding.small
                                color: captureHover.hovered ? Colours.palette.m3surfaceContainerHigh : Colours.palette.m3surfaceContainerLow
                                border.width: 1
                                border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.65)
                                Behavior on color { ColorAnimation { duration: 120 } }
                                HoverHandler { id: captureHover }
                                RowLayout {
                                    id: captureRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: 8
                                    spacing: 8
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: captureCard.modelData.title || qsTr("Untitled capture")
                                            color: Colours.palette.m3onSurface
                                            font: Tokens.font.label.medium
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: String(captureCard.modelData.created || "").replace("T", " ").slice(0, 16)
                                            color: Colours.palette.m3onSurfaceVariant
                                            font: Tokens.font.label.small
                                        }
                                    }
                                    TextButton {
                                        text: qsTr("Organize")
                                        type: ButtonBase.Tonal
                                        font: Tokens.font.label.small
                                        horizontalPadding: 8
                                        verticalPadding: 4
                                        enabled: !indexProcess.running
                                        onClicked: root.organizeCapture(captureCard.modelData.id)
                                    }
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 24
                            visible: root.captures.length === 0 && root.pendingEdits.length === 0
                            spacing: 4
                            MaterialIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "inbox"
                                color: Qt.alpha(Colours.palette.m3onSurfaceVariant, 0.6)
                                fontStyle: Tokens.font.icon.size(26).build()
                            }
                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: qsTr("Inbox is empty.")
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.label.medium
                            }
                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: qsTr("Use the note button to add a new note.")
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.body.small
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            if (root.editorOpen) {
                root.closeEditor();
            } else if (root.inboxOpen) {
                root.inboxOpen = false;
            } else if (searchText.activeFocus) {
                root.forceActiveFocus();
            } else {
                root.closeRequested();
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Slash && !searchText.activeFocus && !root.editorOpen && !root.inboxOpen) {
            searchText.forceActiveFocus();
            event.accepted = true;
        }
    }
}
