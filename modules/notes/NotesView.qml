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
    property string selectedTopic: ""
    property string selectedLessonId: ""
    property string selectedSection: ""
    property string query: ""
    property bool generateOpen: false
    property string pendingDeleteLessonId: ""
    property string pendingDeleteTopic: ""
    property string errorMessage: ""
    property bool manualOpen: false
    property string manualError: ""
    property var noteProposal: null
    property string proposalMode: ""
    property string proposalCourse: ""
    property string proposalLessonTitle: ""
    property string proposalLessonId: ""
    property string proposalContent: ""
    property var proposalRelated: []
    property bool proposalPickingLesson: false
    property var request: ({})
    property bool reloadQueued: false
    // Smart request state: one input for questions, additions, and new topics.
    property int submitSeq: 0
    property string activeRequestId: ""
    property string submitState: "idle"
    property var candidates: []
    property string suggestedAction: ""
    property string inputError: ""
    property string smartMessage: ""
    readonly property bool smartBarVisible: root.inputError.length > 0
        || root.smartMessage.length > 0 || root.candidates.length > 0
        || root.suggestedAction.length > 0
        || root.submitState === "submitting"
    readonly property string smartStatusText: {
        if (root.inputError.length > 0)
            return root.inputError;
        if (root.submitState === "submitting")
            return qsTr("Thinking…");
        if (root.smartMessage.length > 0)
            return root.smartMessage;
        if (root.suggestedAction === "propose_additions")
            return qsTr("Topic exists — propose additions?");
        if (root.suggestedAction === "create_course" && root.candidates.length === 0)
            return qsTr("No matching notes. Create a new course?");
        return "";
    }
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

    readonly property var unseenByTopic: {
        const counts = ({});
        for (const item of root.lessons)
            if (item.unseen)
                counts[item.topic] = (counts[item.topic] || 0) + 1;
        return counts;
    }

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
        root.selectTopic(result.topic);
        root.openLesson(result.lesson_id, result.section || "");
        root.query = "";
    }

    onQueryChanged: searchDebounce.restart()

    function selectTopic(topic, preserveInput): void {
        root.selectedTopic = topic;
        root.selectedLessonId = "";
        root.selectedSection = "";
        if (!preserveInput) {
            root.candidates = [];
            root.suggestedAction = "";
            root.inputError = "";
            root.smartMessage = "";
        }
    }

    function openManualNote(): void {
        root.manualOpen = true;
        root.manualError = "";
        root.noteProposal = null;
        manualBody.text = "";
        Qt.callLater(() => manualBody.forceActiveFocus());
    }

    function closeManualNote(): void {
        if (indexProcess.running)
            return;
        root.manualOpen = false;
        root.manualError = "";
        root.noteProposal = null;
        root.proposalMode = "";
        root.proposalCourse = "";
        root.proposalLessonTitle = "";
        root.proposalLessonId = "";
        root.proposalContent = "";
        root.proposalRelated = [];
        root.proposalPickingLesson = false;
    }

    function submitManualNote(): void {
        if (indexProcess.running)
            return;
        const content = manualBody.text.trim();
        if (!content) {
            root.manualError = qsTr("Write or paste the note content first.");
            manualBody.forceActiveFocus();
            return;
        }
        root.manualError = "";
        root.run("propose-note", {
            content: content,
            preferred_lesson_id: root.selectedLesson?.read_only ? "" : (root.selectedLessonId || "")
        });
    }

    function applyProposal(): void {
        if (indexProcess.running || !root.noteProposal)
            return;
        root.manualError = "";
        const mode = root.proposalMode || "new_course";
        const course = root.proposalCourse.trim();
        if (!course) {
            root.manualError = qsTr("Enter a course name.");
            return;
        }
        if (mode === "append_lesson" && !root.proposalLessonId) {
            root.manualError = qsTr("Choose the lesson to add to.");
            return;
        }
        root.run("apply-note", {
            mode: mode,
            course: course,
            lesson_title: root.proposalLessonTitle.trim(),
            lesson_id: mode === "append_lesson" ? root.proposalLessonId : "",
            content: root.proposalContent,
            related_lesson_ids: root.proposalRelated.map(item => item.id || item)
        });
    }

    function pickProposalCourse(course): void {
        root.proposalCourse = course;
        if (root.proposalMode === "append_lesson" || root.proposalMode === "new_lesson")
            root.proposalMode = "new_lesson";
        if (root.proposalMode === "append_lesson")
            root.proposalLessonId = "";
        if (proposalCourseInput)
            proposalCourseInput.text = course;
    }

    function pickProposalLesson(lesson): void {
        if (!lesson)
            return;
        root.proposalMode = "append_lesson";
        root.proposalCourse = lesson.topic;
        root.proposalLessonId = lesson.id;
        if (!root.proposalLessonTitle.trim())
            root.proposalLessonTitle = lesson.subconcept || "";
        if (proposalCourseInput)
            proposalCourseInput.text = root.proposalCourse;
        if (proposalTitleInput)
            proposalTitleInput.text = root.proposalLessonTitle;
        root.proposalPickingLesson = false;
    }

    function loadProposal(proposal): void {
        root.noteProposal = proposal || null;
        root.proposalMode = proposal?.mode || "new_course";
        root.proposalCourse = proposal?.course || "";
        root.proposalLessonTitle = proposal?.lesson_title || "";
        root.proposalLessonId = proposal?.lesson_id || "";
        root.proposalContent = proposal?.content || "";
        root.proposalRelated = proposal?.related || [];
        root.proposalPickingLesson = false;
        Qt.callLater(() => {
            if (proposalCourseInput)
                proposalCourseInput.text = root.proposalCourse;
            if (proposalTitleInput)
                proposalTitleInput.text = root.proposalLessonTitle;
            if (proposalContentEdit)
                proposalContentEdit.text = root.proposalContent;
        });
    }

    function clearGenerateInput(): void {
        generateText.text = "";
        root.generateOpen = false;
        root.inputError = "";
        root.smartMessage = "";
        root.candidates = [];
        root.suggestedAction = "";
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
            if (action === "list")
                root.reloadQueued = true;
            return;
        }
        root.errorMessage = "";
        root.request = Object.assign({
            action: action
        }, payload);
        indexProcess.command = ["python3", Quickshell.shellPath("scripts/markdown_lessons.py"), action];
        indexProcess.stdinEnabled = true;
        indexProcess.running = true;
    }

    function submitTopic(): void {
        root.submitTopicWith("auto", root.selectedTopic, root.selectedLessonId);
    }

    function submitTopicWith(modeHint, topic, lessonId): void {
        if (indexProcess.running)
            return;
        const text = generateText.text.trim();
        if (!text)
            return;
        root.submitSeq += 1;
        root.activeRequestId = "req_" + root.submitSeq + "_" + Date.now();
        root.inputError = "";
        root.smartMessage = "";
        root.candidates = [];
        root.suggestedAction = "";
        root.submitState = "submitting";
        root.generateOpen = true;
        root.run("smart-request", {
            request_id: root.activeRequestId,
            text: text,
            selected_topic: topic || "",
            selected_lesson_id: lessonId || "",
            mode_hint: modeHint || "auto"
        });
    }

    function pickCandidate(candidate): void {
        if (!candidate)
            return;
        const text = generateText.text.trim();
        const question = /\?$/.test(text)
            || /^(what|how|why|when|where|which|who|can|could|does|do|is|are|was|were|should|explain|describe|compare|tell me|give me|list|show me)\b/i.test(text);
        const mutation = /(^|\s)(add|append|expand|extend|include|cover|update|merge|fix|improve|insert)\b/i.test(text);
        if (question) {
            root.submitTopicWith("ask", candidate.topic, candidate.lesson_id);
        } else if (mutation) {
            root.submitTopicWith("propose_additions", candidate.topic, candidate.lesson_id);
        } else {
            root.selectTopic(candidate.topic, true);
            if (candidate.lesson_id)
                root.openLesson(candidate.lesson_id);
            root.clearGenerateInput();
        }
    }

    function handleSmartResult(result): void {
        const status = result.status || "";
        root.inputError = "";
        root.smartMessage = result.message || "";
        if (status === "answered") {
            const lessonId = result.lesson_id || result.target_lesson_id || "";
            root.candidates = [];
            root.suggestedAction = "";
            if (result.topic)
                root.selectTopic(result.topic, true);
            if (lessonId)
                root.openLesson(lessonId);
            if (lessonId) {
                lessonView.applyReview({
                    lessonId: lessonId,
                    question: result.question || generateText.text.trim(),
                    answer: result.answer || "",
                    requestId: result.request_id || "",
                    suggestions: result.suggestions || []
                });
            }
            root.clearGenerateInput();
        } else if (status === "proposed") {
            const lessonId = result.target_lesson_id || result.lesson_id || "";
            root.candidates = [];
            root.suggestedAction = "";
            if (result.topic)
                root.selectTopic(result.topic, true);
            if (lessonId)
                root.openLesson(lessonId);
            if (lessonId) {
                lessonView.applyReview({
                    lessonId: lessonId,
                    question: result.question || generateText.text.trim(),
                    answer: result.answer || "",
                    requestId: result.request_id || "",
                    suggestions: result.suggestions || []
                });
            }
            root.clearGenerateInput();
        } else if (status === "existing_topic") {
            const lessonId = result.target_lesson_id || result.lesson_id || "";
            root.candidates = [];
            root.suggestedAction = "propose_additions";
            if (result.topic)
                root.selectTopic(result.topic, true);
            if (lessonId)
                root.openLesson(lessonId);
            root.generateOpen = true;
        } else if (status === "created") {
            const lessonId = result.lesson_id || "";
            root.candidates = [];
            root.suggestedAction = "";
            if (result.topic)
                root.selectTopic(result.topic, true);
            if (lessonId)
                root.openLesson(lessonId);
            root.clearGenerateInput();
        } else if (status === "ambiguous") {
            root.candidates = result.candidates || [];
            root.suggestedAction = "create_course";
            root.generateOpen = true;
        } else if (status === "read_only") {
            root.candidates = [];
            root.suggestedAction = "create_course";
            root.inputError = result.message || qsTr("This topic is read-only.");
            root.generateOpen = true;
        } else {
            root.inputError = result.message || qsTr("The request did not produce a result.");
        }
    }

    function finish(text): void {
        try {
            const result = JSON.parse(text);
            if (result.request_id && result.request_id !== root.activeRequestId)
                return;
            if (root.request.action === "smart-request")
                root.submitState = "idle";
            if (!result.success) {
                if (root.request.action === "smart-request") {
                    root.inputError = result.error || qsTr("The lesson action failed.");
                    root.generateOpen = true;
                } else if (root.request.action === "propose-note" || root.request.action === "apply-note") {
                    root.manualError = result.error || qsTr("The note could not be saved.");
                } else {
                    root.errorMessage = result.error || qsTr("The lesson action failed.");
                }
            } else {
                if (Array.isArray(result.lessons))
                    root.lessons = result.lessons;
                if (root.request.action === "delete-lesson" || root.request.action === "delete-topic") {
                    root.pendingDeleteLessonId = "";
                    root.pendingDeleteTopic = "";
                }
                if (root.request.action === "smart-request") {
                    root.handleSmartResult(result);
                } else if (root.request.action === "propose-note") {
                    root.loadProposal(result.proposal);
                } else if (root.request.action === "apply-note") {
                    root.closeManualNote();
                    if (result.topic)
                        root.selectTopic(result.topic, true);
                    if (result.lesson_id)
                        root.openLesson(result.lesson_id);
                } else if (!root.selectedTopic || !root.topics.includes(root.selectedTopic)) {
                    root.selectTopic(root.visibleTopics[0] || root.topics[0] || "");
                } else if (root.selectedLessonId && !root.selectedLesson) {
                    root.selectedLessonId = "";
                }
            }
        } catch (error) {
            if (root.request.action === "smart-request") {
                root.submitState = "idle";
                root.inputError = qsTr("The lesson index returned an invalid response.");
            } else if (root.request.action === "propose-note" || root.request.action === "apply-note") {
                root.manualError = qsTr("The lesson index returned an invalid response.");
            } else {
                root.errorMessage = qsTr("The lesson index returned an invalid response.");
            }
        }
        if (root.reloadQueued) {
            root.reloadQueued = false;
            Qt.callLater(() => root.run("list"));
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
        onExited: stdinEnabled = true
    }

    Process {
        id: searchProcess
        stdinEnabled: true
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
        root.submitSeq += 1;
        root.activeRequestId = "";
        root.submitState = "idle";
        if (visible) {
            root.generateOpen = false;
            generateText.text = "";
            root.candidates = [];
            root.suggestedAction = "";
            root.inputError = "";
            root.smartMessage = "";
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
            height: root.smartBarVisible ? 82 : 48
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onPressed: root.moveRequested()
            }
            RowLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 48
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
                                    implicitWidth: topicLabel.implicitWidth + 18
                                    implicitHeight: 27
                                    radius: 7
                                    color: root.selectedTopic === modelData ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerLow
                                    border.width: 1
                                    border.color: root.selectedTopic === modelData ? Qt.alpha(Colours.palette.m3primary, 0.7) : Qt.alpha(Colours.palette.m3outlineVariant, 0.65)
                                    StyledText {
                                        id: topicLabel
                                        anchors.centerIn: parent
                                        text: topicPill.modelData
                                        color: root.selectedTopic === topicPill.modelData ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                        font: Tokens.font.label.small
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
                    visible: !root.generateOpen
                    icon: "add"
                    type: ButtonBase.Text
                    font: Tokens.font.icon.small
                    onClicked: {
                        root.inputError = "";
                        root.smartMessage = "";
                        root.candidates = [];
                        root.suggestedAction = "";
                        root.generateOpen = true;
                        Qt.callLater(() => generateText.forceActiveFocus());
                    }
                }
                IconButton {
                    visible: !root.generateOpen && !root.manualOpen
                    icon: "note_add"
                    type: ButtonBase.Text
                    font: Tokens.font.icon.small
                    onClicked: root.openManualNote()
                }
                Rectangle {
                    id: generateInput
                    visible: root.generateOpen
                    Layout.preferredWidth: 250
                    Layout.preferredHeight: 31
                    radius: 7
                    color: Colours.palette.m3surface
                    border.width: 1
                    border.color: root.inputError.length > 0
                        ? Colours.palette.m3error
                        : (generateText.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.55))
                    opacity: indexProcess.running ? 0.65 : 1
                    MaterialIcon {
                        id: generateIcon
                        anchors.left: parent.left
                        anchors.leftMargin: 9
                        anchors.verticalCenter: parent.verticalCenter
                        text: indexProcess.running ? "hourglass_top" : "auto_awesome"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.small
                    }
                    TextInput {
                        id: generateText
                        anchors.left: generateIcon.right
                        anchors.leftMargin: 7
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.topMargin: 4
                        anchors.bottomMargin: 4
                        verticalAlignment: TextInput.AlignVCenter
                        color: Colours.palette.m3onSurface
                        font: Qt.font({
                            family: Tokens.font.body.small.family,
                            pixelSize: 13,
                            weight: Tokens.font.body.small.weight
                        })
                        selectByMouse: true
                        clip: true
                        enabled: !indexProcess.running
                        onTextEdited: {
                            root.inputError = "";
                            root.smartMessage = "";
                            root.candidates = [];
                            root.suggestedAction = "";
                        }
                        onEditingFinished: {
                            if (!text.trim() && !indexProcess.running)
                                root.generateOpen = false;
                        }
                        onAccepted: {
                            if (!indexProcess.running)
                                root.submitTopic();
                        }
                    }
                    StyledText {
                        anchors.left: generateText.left
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !generateText.text && (!generateText.activeFocus || indexProcess.running)
                        text: indexProcess.running
                            ? qsTr("Thinking…")
                            : (root.suggestedAction === "propose_additions" ? qsTr("Propose additions…") : qsTr("Ask about notes or add a topic…"))
                        color: Colours.palette.m3onSurfaceVariant
                        font: Qt.font({
                            family: Tokens.font.body.small.family,
                            pixelSize: 13,
                            weight: Tokens.font.body.small.weight
                        })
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
            RowLayout {
                id: smartBar
                visible: root.smartBarVisible
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: 48
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                height: 34
                spacing: 6
                StyledText {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    text: root.smartStatusText
                    color: root.inputError.length > 0 ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
                Row {
                    spacing: 5
                    Repeater {
                        model: root.candidates
                        delegate: Rectangle {
                            id: candidateChip
                            required property var modelData
                            implicitWidth: candidateLabel.implicitWidth + 16
                            implicitHeight: 24
                            radius: 6
                            color: Colours.palette.m3surfaceContainerHigh
                            border.width: 1
                            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.65)
                            StyledText {
                                id: candidateLabel
                                anchors.centerIn: parent
                                text: (candidateChip.modelData.topic || "")
                                    + (candidateChip.modelData.subconcept ? " · " + candidateChip.modelData.subconcept : "")
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.label.small
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.pickCandidate(candidateChip.modelData)
                            }
                        }
                    }
                    Rectangle {
                        visible: root.suggestedAction === "propose_additions"
                        implicitWidth: proposeLabel.implicitWidth + 16
                        implicitHeight: 24
                        radius: 6
                        color: Colours.palette.m3secondaryContainer
                        StyledText {
                            id: proposeLabel
                            anchors.centerIn: parent
                            text: qsTr("Propose additions")
                            color: Colours.palette.m3onSecondaryContainer
                            font: Tokens.font.label.small
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.submitTopicWith("propose_additions", root.selectedTopic, root.selectedLessonId)
                        }
                    }
                    Rectangle {
                        visible: root.suggestedAction === "create_course"
                        implicitWidth: createLabel.implicitWidth + 16
                        implicitHeight: 24
                        radius: 6
                        color: Colours.palette.m3surfaceContainerHigh
                        StyledText {
                            id: createLabel
                            anchors.centerIn: parent
                            text: qsTr("Create new course")
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.label.small
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.submitTopicWith("create_course", "", "")
                        }
                    }
                }
            }
        }

        Item {
            id: lessonBar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: header.bottom
            height: 39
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
            visible: !!root.selectedLesson && !root.searching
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
            onLessonMoved: (movedId, topic) => {
                root.run("list");
                if (topic)
                    root.selectTopic(topic, true);
                if (movedId)
                    root.openLesson(movedId);
            }
        }
        Flickable {
            id: topicIndex
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: lessonBar.bottom
            anchors.bottom: parent.bottom
            anchors.margins: 12
            visible: !!root.selectedTopic && !root.selectedLesson && !root.searching
            contentWidth: width
            contentHeight: indexColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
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
                                width: parent.width
                                height: Math.max(32, lessonTitle.implicitHeight + 8)
                                radius: Tokens.rounding.small
                                color: "transparent"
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
                                    width: branchContent.width
                                    height: Math.max(25, sectionLabel.implicitHeight + 4)
                                    radius: Tokens.rounding.small
                                    color: "transparent"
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
            anchors.margins: 12
            visible: root.searching
            contentWidth: width
            contentHeight: resultsColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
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
            visible: !root.selectedTopic && !root.errorMessage && !root.searching
            text: Tr.tr("Add a note or generate a course.")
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

        Rectangle {
            id: manualEditor
            anchors.fill: parent
            z: 10
            visible: root.manualOpen
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surface

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: root.noteProposal ? "checklist" : "note_add"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.small
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: root.noteProposal ? qsTr("Review note") : qsTr("New note")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                    }
                    TextButton {
                        text: root.noteProposal ? qsTr("Back") : qsTr("Cancel")
                        type: ButtonBase.Text
                        font: Tokens.font.label.small
                        horizontalPadding: 8
                        verticalPadding: 4
                        enabled: !indexProcess.running
                        onClicked: {
                            if (root.noteProposal) {
                                root.noteProposal = null;
                                root.manualError = "";
                                Qt.callLater(() => manualBody.forceActiveFocus());
                            } else {
                                root.closeManualNote();
                            }
                        }
                    }
                    TextButton {
                        visible: !root.noteProposal
                        text: indexProcess.running ? qsTr("Filing…") : qsTr("Continue")
                        type: ButtonBase.Tonal
                        font: Tokens.font.label.small
                        horizontalPadding: 8
                        verticalPadding: 4
                        enabled: !indexProcess.running
                        onClicked: root.submitManualNote()
                    }
                    TextButton {
                        visible: !!root.noteProposal
                        text: indexProcess.running ? qsTr("Saving…") : qsTr("Save note")
                        type: ButtonBase.Tonal
                        font: Tokens.font.label.small
                        horizontalPadding: 8
                        verticalPadding: 4
                        enabled: !indexProcess.running
                        onClicked: root.applyProposal()
                    }
                }
                Rectangle {
                    visible: !root.noteProposal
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
                ColumnLayout {
                    visible: !!root.noteProposal
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        StyledText {
                            text: qsTr("Course")
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                        TextInput {
                            id: proposalCourseInput
                            Layout.fillWidth: true
                            text: root.proposalCourse
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.body.small
                            selectByMouse: true
                            clip: true
                            enabled: !indexProcess.running
                            onTextEdited: {
                                root.proposalCourse = text;
                                root.manualError = "";
                                if (root.proposalMode === "append_lesson") {
                                    root.proposalMode = "new_lesson";
                                    root.proposalLessonId = "";
                                }
                            }
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: 1
                                color: proposalCourseInput.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.7)
                            }
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 5
                        Repeater {
                            model: root.topics.filter(topic => root.lessons.some(item => item.topic === topic && !item.read_only))
                            delegate: Rectangle {
                                id: proposalCourseChip
                                required property var modelData
                                implicitWidth: courseChipLabel.implicitWidth + 14
                                implicitHeight: 22
                                radius: 6
                                color: root.proposalCourse === modelData ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerHigh
                                StyledText {
                                    id: courseChipLabel
                                    anchors.centerIn: parent
                                    text: proposalCourseChip.modelData
                                    color: Colours.palette.m3onSurface
                                    font: Tokens.font.label.small
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.pickProposalCourse(proposalCourseChip.modelData)
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        StyledText {
                            text: root.proposalMode === "append_lesson" ? qsTr("Add to lesson") : qsTr("Lesson title")
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                        TextInput {
                            id: proposalTitleInput
                            Layout.fillWidth: true
                            text: root.proposalLessonTitle
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.body.small
                            selectByMouse: true
                            clip: true
                            enabled: !indexProcess.running
                            onTextEdited: {
                                root.proposalLessonTitle = text;
                                root.manualError = "";
                                if (root.proposalMode === "append_lesson" && root.proposalLessonId) {
                                    root.proposalMode = "new_lesson";
                                    root.proposalLessonId = "";
                                }
                            }
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: 1
                                color: proposalTitleInput.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.7)
                            }
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        visible: root.proposalMode === "append_lesson" && !!root.proposalLessonId
                        text: qsTr("Appending to existing lesson in %1").arg(root.proposalCourse)
                        color: Colours.palette.m3primary
                        font: Tokens.font.label.small
                        wrapMode: Text.Wrap
                    }
                    TextButton {
                        text: root.proposalPickingLesson ? qsTr("Hide multiple choices") : qsTr("Multiple choices…")
                        type: ButtonBase.Text
                        font: Tokens.font.label.small
                        horizontalPadding: 4
                        verticalPadding: 2
                        enabled: !indexProcess.running
                        onClicked: root.proposalPickingLesson = !root.proposalPickingLesson
                    }
                    Flow {
                        Layout.fillWidth: true
                        visible: root.proposalPickingLesson
                        spacing: 5
                        Repeater {
                            model: root.lessons.filter(item => !item.read_only && item.topic.toLowerCase() === root.proposalCourse.trim().toLowerCase())
                            delegate: Rectangle {
                                id: proposalLessonChip
                                required property var modelData
                                implicitWidth: lessonChoiceLabel.implicitWidth + 14
                                implicitHeight: 22
                                radius: 6
                                color: root.proposalLessonId === modelData.id ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHigh
                                StyledText {
                                    id: lessonChoiceLabel
                                    anchors.centerIn: parent
                                    text: proposalLessonChip.modelData.subconcept
                                    color: root.proposalLessonId === proposalLessonChip.modelData.id ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                                    font: Tokens.font.label.small
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.pickProposalLesson(proposalLessonChip.modelData)
                                }
                            }
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        visible: root.topics.length > 0
                        text: qsTr("Course chips pick an existing course and add a new lesson there. Use Multiple choices to append to a lesson.")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        wrapMode: Text.WordWrap
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 7
                        color: Colours.palette.m3surfaceContainerLow
                        border.width: 1
                        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 2
                            contentWidth: width
                            contentHeight: proposalContentEdit.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: ScrollBar {}
                            TextArea {
                                id: proposalContentEdit
                                width: parent.width
                                padding: 9
                                text: root.proposalContent
                                wrapMode: TextEdit.Wrap
                                selectByMouse: true
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.body.small
                                background: null
                                enabled: !indexProcess.running
                                onTextChanged: {
                                    if (root.noteProposal && text !== root.proposalContent)
                                        root.proposalContent = text;
                                }
                            }
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        visible: root.proposalRelated.length > 0
                        text: qsTr("Related: %1").arg(root.proposalRelated.map(item => item.topic + " · " + item.subconcept).join(", "))
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        wrapMode: Text.Wrap
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !!root.manualError
                    text: root.manualError
                    color: Colours.palette.m3error
                    font: Tokens.font.label.small
                    wrapMode: Text.Wrap
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !root.noteProposal
                    text: qsTr("Nothing is saved until you review and approve. AI cleans clipboard noise and proposes a course and lesson.")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            if (root.manualOpen && root.noteProposal) {
                root.noteProposal = null;
                root.manualError = "";
                Qt.callLater(() => manualBody.forceActiveFocus());
            } else if (root.manualOpen) {
                root.closeManualNote();
            } else if (generateText.activeFocus) {
                generateText.text = "";
                root.generateOpen = false;
                root.candidates = [];
                root.suggestedAction = "";
                root.inputError = "";
                root.smartMessage = "";
                root.forceActiveFocus();
            } else if (searchText.activeFocus) {
                root.forceActiveFocus();
            } else {
                root.closeRequested();
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Slash && !searchText.activeFocus && !generateText.activeFocus && !root.manualOpen) {
            searchText.forceActiveFocus();
            event.accepted = true;
        }
    }
}