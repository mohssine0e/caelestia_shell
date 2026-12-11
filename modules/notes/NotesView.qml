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

Item {
    id: root
    focus: true

    signal closeRequested()
    signal moveRequested()

    property var lessons: []
    property string selectedTopic: ""
    property string selectedLessonId: ""
    property string query: ""
    property string errorMessage: ""
    property var request: ({})
    property bool reloadQueued: false
    readonly property var topics: {
        const names = []
        for (const item of root.lessons)
            if (!names.includes(item.topic)) names.push(item.topic)
        return names
    }
    readonly property var topicLessons: root.lessons.filter(item => item.topic === root.selectedTopic)
    readonly property var selectedLesson: root.lessons.find(item => item.id === root.selectedLessonId) || null
    readonly property var visibleTopics: root.topics.filter(topic => {
        const q = root.query.trim().toLowerCase()
        return !q || topic.toLowerCase().includes(q) || root.lessons.some(item =>
            item.topic === topic && (item.title.toLowerCase().includes(q) || item.subconcept.toLowerCase().includes(q)))
    })

    function selectTopic(topic): void {
        root.selectedTopic = topic
        const first = root.lessons.find(item => item.topic === topic)
        root.selectedLessonId = first ? first.id : ""
    }

    function run(action, payload = ({})): void {
        if (indexProcess.running) {
            if (action === "list") root.reloadQueued = true
            return
        }
        root.errorMessage = ""
        root.request = Object.assign({ action: action }, payload)
        indexProcess.command = ["python3", Quickshell.shellPath("scripts/markdown_lessons.py"), action]
        indexProcess.running = true
    }

    function finish(text): void {
        try {
            const result = JSON.parse(text)
            if (!result.success) {
                root.errorMessage = result.error || qsTr("The lesson action failed.")
            } else {
                root.lessons = result.lessons || []
                if (root.request.action === "generate") {
                    generateInput.text = ""
                    root.selectedLessonId = result.lesson_id || ""
                    root.selectedTopic = root.lessons.find(item => item.id === root.selectedLessonId)?.topic || ""
                } else if (!root.selectedLesson || !root.lessons.some(item => item.id === root.selectedLessonId)) {
                    root.selectTopic(root.visibleTopics[0] || root.topics[0] || "")
                }
            }
        } catch (error) {
            root.errorMessage = qsTr("The lesson index returned an invalid response.")
        }
        if (root.reloadQueued) {
            root.reloadQueued = false
            Qt.callLater(() => root.run("list"))
        }
    }

    Process {
        id: indexProcess
        stdinEnabled: true
        onStarted: write(JSON.stringify(root.request) + "\n")
        stdout: StdioCollector { onStreamFinished: root.finish(text) }
    }

    Component.onCompleted: root.run("list")
    onVisibleChanged: {
        if (visible) {
            root.run("list")
            root.forceActiveFocus()
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Tokens.rounding.medium
        color: Colours.palette.m3surface
        border.width: 1
        border.color: Colours.palette.m3outlineVariant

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
                anchors.leftMargin: 14
                anchors.rightMargin: 10
                spacing: 8
                Flickable {
                    id: topicsScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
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
                                color: root.selectedTopic === modelData
                                    ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerLow
                                StyledText {
                                    id: topicLabel
                                    anchors.centerIn: parent
                                    text: topicPill.modelData
                                    color: root.selectedTopic === topicPill.modelData
                                        ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.small
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.selectTopic(topicPill.modelData)
                                }
                            }
                        }
                    }
                }
                TextField {
                    id: generateInput
                    Layout.preferredWidth: 175
                    Layout.preferredHeight: 31
                    placeholderText: indexProcess.running ? qsTr("Generating…") : qsTr("AI generate topic…")
                    enabled: !indexProcess.running
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.small
                    background: Rectangle {
                        radius: 7
                        color: Colours.palette.m3surfaceContainerLow
                        border.width: generateInput.activeFocus ? 1 : 0
                        border.color: Colours.palette.m3primary
                    }
                    onAccepted: if (text.trim()) root.run("generate", { topic: text.trim() })
                }
                TextField {
                    id: searchInput
                    Layout.preferredWidth: 150
                    Layout.preferredHeight: 31
                    placeholderText: qsTr("Search /…")
                    text: root.query
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.small
                    background: Rectangle {
                        radius: 7
                        color: Colours.palette.m3surfaceContainerLow
                        border.width: searchInput.activeFocus ? 1 : 0
                        border.color: Colours.palette.m3primary
                    }
                    onTextEdited: root.query = text
                }
                IconButton {
                    icon: "refresh"
                    type: ButtonBase.Text
                    onClicked: root.run("list")
                }
                IconButton {
                    icon: "close"
                    type: ButtonBase.Text
                    onClicked: root.closeRequested()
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
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                contentWidth: lessonRow.implicitWidth
                contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Row {
                    id: lessonRow
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 5
                    Repeater {
                        model: root.topicLessons
                        delegate: Rectangle {
                            id: lessonPill
                            required property var modelData
                            implicitWidth: lessonLabel.implicitWidth + 18
                            implicitHeight: 25
                            radius: 6
                            color: root.selectedLessonId === modelData.id
                                ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHigh
                            StyledText {
                                id: lessonLabel
                                anchors.centerIn: parent
                                text: lessonPill.modelData.subconcept
                                color: root.selectedLessonId === lessonPill.modelData.id
                                    ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectedLessonId = lessonPill.modelData.id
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
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: lessonBar.bottom
            anchors.bottom: parent.bottom
            visible: !!root.selectedLesson
            lessonId: root.selectedLessonId
            filePath: root.selectedLesson?.path || ""
            readOnly: root.selectedLesson?.read_only || false
            onLessonsChanged: root.run("list")
        }
        StyledText {
            anchors.centerIn: parent
            visible: !root.selectedLesson && !root.errorMessage
            text: qsTr("Generate a course or add Markdown lessons to docs/notes.")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.medium
        }
        StyledText {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 16
            visible: !!root.errorMessage
            text: root.errorMessage
            color: Colours.palette.m3error
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            if (searchInput.activeFocus || generateInput.activeFocus) root.forceActiveFocus()
            else root.closeRequested()
            event.accepted = true
        } else if (event.key === Qt.Key_Slash && !searchInput.activeFocus && !generateInput.activeFocus) {
            searchInput.forceActiveFocus()
            event.accepted = true
        }
    }
}
