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
    property var request: ({})
    property bool reloadQueued: false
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

    // ── Content search ─────────────────────────────────────────
    // The field used to filter lesson titles only; from two characters on it
    // searches the lesson bodies too, via markdown_lessons.py search.
    property var searchResults: []
    property string searchQuery: ""
    property bool searchRunning: false
    readonly property bool searching: root.searchQuery.length >= 2

    // Last lesson read, offered as a resume chip.
    property var readingLast: null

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

    function selectTopic(topic): void {
        root.selectedTopic = topic;
        root.selectedLessonId = "";
        root.selectedSection = "";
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

    function finish(text): void {
        try {
            const result = JSON.parse(text);
            if (!result.success) {
                root.errorMessage = result.error || qsTr("The lesson action failed.");
            } else {
                root.lessons = result.lessons || [];
                if (result.reading !== undefined)
                    root.readingLast = result.reading?.last ?? null;
                if (root.request.action === "delete-lesson" || root.request.action === "delete-topic") {
                    root.pendingDeleteLessonId = "";
                    root.pendingDeleteTopic = "";
                }
                if (root.request.action === "generate") {
                    generateText.text = "";
                    root.generateOpen = false;
                    root.selectTopic(root.lessons.find(item => item.id === result.lesson_id)?.topic || "");
                } else if (!root.selectedTopic || !root.topics.includes(root.selectedTopic)) {
                    root.selectTopic(root.visibleTopics[0] || root.topics[0] || "");
                } else if (root.selectedLessonId && !root.selectedLesson) {
                    root.selectedLessonId = "";
                }
            }
        } catch (error) {
            root.errorMessage = qsTr("The lesson index returned an invalid response.");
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
        // Closing stdin after each write would otherwise leave it closed for
        // every later action, which needs a payload.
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
            // Closing stdin gives the script its EOF; reopen it for the next run.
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
            root.generateOpen = false;
            generateText.text = "";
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
            height: 48
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onPressed: root.moveRequested()
            }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 8
                Rectangle {
                    id: continueChip

                    visible: !!root.readingLast && !root.searching
                    Layout.preferredWidth: visible ? continueLabel.implicitWidth + 18 : 0
                    implicitHeight: 27
                    radius: 7
                    color: Colours.palette.m3primaryContainer
                    border.width: 1
                    border.color: Qt.alpha(Colours.palette.m3primary, 0.5)

                    StyledText {
                        id: continueLabel

                        anchors.centerIn: parent
                        text: Tr.tr("Continue · %1").arg(root.readingLast ? (root.readingLast.subconcept || root.readingLast.title || "") : "")
                        color: Colours.palette.m3onPrimaryContainer
                        font: Tokens.font.label.small
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const last = root.readingLast;
                            if (!last)
                                return;
                            root.selectTopic(last.topic);
                            root.openLesson(last.id, last.section);
                        }
                    }
                }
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
                                    // Unread marker: this topic has a lesson whose content
                                    // changed or that has never been read.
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
                        root.generateOpen = true;
                        Qt.callLater(() => generateText.forceActiveFocus());
                    }
                }
                Rectangle {
                    id: generateInput
                    visible: root.generateOpen
                    Layout.preferredWidth: 175
                    Layout.preferredHeight: 31
                    radius: 7
                    color: Colours.palette.m3surface
                    border.width: 1
                    border.color: generateText.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.55)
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
                        onEditingFinished: {
                            if (!text.trim() && !indexProcess.running)
                                root.generateOpen = false;
                        }
                        onAccepted: {
                            const topic = text.trim();
                            if (topic)
                                root.run("generate", {
                                    topic: topic
                                });
                        }
                    }
                    StyledText {
                        anchors.left: generateText.left
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !generateText.text && (!generateText.activeFocus || indexProcess.running)
                        text: indexProcess.running ? qsTr("Generating…") : qsTr("AI generate topic…")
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
            onLessonsChanged: root.run("list")
            onDeleteRequested: root.requestDeleteLesson()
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
        // ── Content search results ─────────────────────────────
        // Shown instead of the index or a lesson while the query has two or
        // more characters, so a phrase inside a lesson can be found and opened
        // at the section that contains it.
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

                        HoverHandler {
                            id: resultHover
                        }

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
            text: Tr.tr("Capture a note with Super+/ or generate a course.")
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
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            if (generateText.activeFocus) {
                generateText.text = "";
                root.generateOpen = false;
                root.forceActiveFocus();
            } else if (searchText.activeFocus) {
                root.forceActiveFocus();
            } else {
                root.closeRequested();
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Slash && !searchText.activeFocus && !generateText.activeFocus) {
            searchText.forceActiveFocus();
            event.accepted = true;
        }
    }
}
