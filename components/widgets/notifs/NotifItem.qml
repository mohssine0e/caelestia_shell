pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import Caelestia.Scheme
import qs.components
import qs.utils

StyledRect {
    id: root

    required property NotifData modelData
    property int repeatCount: 1
    required property bool expanded
    required property color expandedColour
    required property color avatarColour
    required property color buttonColour
    property bool showAvatar: true
    property bool single: false
    property bool ready: true
    property bool headerActions: false
    property real headerHeight
    property real headerTitleWidth

    readonly property bool critical: modelData.urgency === NotifData.Critical
    readonly property bool low: modelData.urgency === NotifData.Low
    readonly property bool redundantSummary: {
        const sum = String(modelData.summary ?? "").trim().toLowerCase();
        const app = String(modelData.appName ?? "").trim().toLowerCase();
        return sum.length === 0 || sum === app;
    }
    readonly property string cleanedBody: Strings.cleanNotifBody(modelData.body)
    readonly property bool htmlBody: /<[a-z][\s\S]*>/i.test(cleanedBody)
    readonly property bool markdownBody: !htmlBody && /[*_`#\[\]]/.test(cleanedBody)
    readonly property StyledText body: (expandedContent.item as ExpandedBody)?.body ?? null
    readonly property real padding: single ? 0 : Tokens.padding.medium
    readonly property real compactAvatarSize: 22
    readonly property real compactIconSpace: !expanded && showAvatar ? compactAvatarSize + Tokens.spacing.small : 0
    readonly property real headerSummaryOffset: -(headerHeight + summaryHeightMetrics.height) / 2
    readonly property real inset: expanded ? padding : 0
    readonly property real summaryOffset: single && !expanded ? headerSummaryOffset : inset
    readonly property real compactBodyOffset: compactIconSpace + (single || redundantSummary ? 0 : summaryMetrics.width + Tokens.spacing.small)
    readonly property real nonAnimHeight: {
        if (!expanded)
            return Math.max(summaryHeightMetrics.height, showAvatar ? compactAvatarSize : 0);
        const summaryHeight = root.redundantSummary ? 0 : summary.implicitHeight;
        const contentHeight = summaryHeight + expandedContent.implicitHeight + expandedContent.anchors.topMargin + padding * 2;
        return single ? contentHeight : Math.max(contentHeight, TokenConfig.sizes.notifs.image + Tokens.padding.extraSmall * 2);
    }

    signal linkActivated

    implicitHeight: nonAnimHeight

    radius: Tokens.rounding.medium
    color: {
        const c = root.critical ? Colours.palette.secondaryContainer : root.expandedColour;
        return expanded && !single ? c : Qt.alpha(c, 0);
    }
    border.width: expanded && !single ? 1 : 0
    border.color: root.critical ? Qt.alpha(Colours.palette.error, 0.5) : Qt.alpha(Colours.palette.outlineVariant, 0.55)

    TextMetrics {
        id: summaryHeightMetrics

        font: dummySummary.font
        text: " " // Use this height to prevent weird characters from changing the line height
    }

    TextMetrics {
        id: summaryMetrics

        font: dummySummary.font
        text: root.modelData.summary
        elide: Text.ElideRight
        elideWidth: root.single ? root.headerTitleWidth : Math.max(0, root.width - root.inset - Tokens.spacing.small * 2 - 120)
    }

    WrappedLoader {
        id: avatar

        shouldBeActive: root.expanded && root.showAvatar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.topMargin: Tokens.padding.extraSmall
        anchors.leftMargin: -(TokenConfig.sizes.notifs.image + Tokens.spacing.medium)

        sourceComponent: NotifAvatar {
            owner: root.modelData
            image: root.modelData.image
            icon: root.modelData.appIcon
            urgency: root.modelData.urgency
            lowFillColour: root.avatarColour
            summary: root.modelData.summary
            progress: root.modelData.progress / 100
        }
    }

    WrappedLoader {
        id: compactAvatar

        shouldBeActive: !root.expanded && root.showAvatar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.topMargin: Math.round((root.nonAnimHeight - root.compactAvatarSize) / 2)

        sourceComponent: NotifAvatar {
            owner: root.modelData
            image: root.modelData.image
            icon: root.modelData.appIcon
            urgency: root.modelData.urgency
            lowFillColour: root.avatarColour
            summary: root.modelData.summary
            progress: root.modelData.progress / 100
            avatarSize: root.compactAvatarSize
        }
    }

    WrappedLoader {
        id: compactSummary

        shouldBeActive: !root.expanded && !root.redundantSummary
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.leftMargin: root.inset + root.compactIconSpace
        anchors.topMargin: root.summaryOffset

        sourceComponent: StyledText {
            animate: root.ready
            text: summaryMetrics.elidedText
            color: root.critical ? Colours.palette.onSecondaryContainer : root.low ? Colours.palette.onSurfaceVariant : Colours.palette.onSurface
        }

        Behavior on anchors.leftMargin {
            Anim {}
        }

        Behavior on anchors.topMargin {
            Anim {}
        }
    }

    StyledText {
        id: dummySummary

        anchors.top: parent.top
        anchors.left: parent.left

        visible: false
        text: root.redundantSummary ? "" : root.modelData.summary
    }

    StyledText {
        id: repeats

        visible: root.repeatCount > 1 && !root.expanded
        anchors.right: parent.right
        anchors.top: parent.top
        text: visible ? "×" + root.repeatCount : ""
        color: Colours.palette.primary
        font: Tokens.font.label.medium
    }

    WrappedLoader {
        id: compactBody

        shouldBeActive: !root.expanded
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.rightMargin: repeats.visible ? repeats.implicitWidth + Tokens.spacing.small : 0
        anchors.leftMargin: root.inset + root.compactBodyOffset
        anchors.topMargin: root.single && root.expanded ? summary.implicitHeight + expandedContent.anchors.topMargin : root.inset

        sourceComponent: StyledText {
            animate: root.ready
            readonly property bool richPreview: root.markdownBody && typeof CUtils.elideMarkdown === "function"
            width: parent.width
            textFormat: richPreview ? Text.RichText : Text.PlainText
            text: richPreview ? CUtils.elideMarkdown(root.cleanedBody, font, Math.max(0, width)) : Strings.stripHtml(root.modelData.body).replace(/\n/g, " ")
            elide: Text.ElideRight
            color: root.critical ? Colours.palette.secondary : root.low ? Colours.palette.outline : Colours.palette.onSurfaceVariant
        }

        Behavior on anchors.leftMargin {
            Anim {}
        }

        Behavior on anchors.topMargin {
            Anim {}
        }
    }

    WrappedLoader {
        id: summary

        shouldBeActive: root.expanded && !root.redundantSummary
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.leftMargin: root.inset
        anchors.topMargin: root.summaryOffset
        width: root.width - root.padding * 2 - (root.headerActions ? headerActionsRow.implicitWidth + Tokens.spacing.small : timeStr.implicitWidth + Tokens.spacing.small)

        sourceComponent: StyledText {
            animate: root.ready
            width: parent.width
            text: root.modelData.summary
            color: root.critical ? Colours.palette.onSecondaryContainer : root.low ? Colours.palette.onSurfaceVariant : Colours.palette.onSurface
            wrapMode: Text.Wrap
        }

        Behavior on anchors.leftMargin {
            Anim {}
        }

        Behavior on anchors.topMargin {
            Anim {}
        }
    }

    WrappedLoader {
        id: leftTime

        shouldBeActive: root.expanded && root.redundantSummary
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.topMargin: root.padding + 2
        anchors.leftMargin: root.inset

        sourceComponent: StyledText {
            animate: true
            text: Tr.trMarked(root.modelData.timeStr)
            color: root.critical ? Colours.palette.onSecondaryContainer : Colours.palette.outline
            font: Tokens.font.body.small
        }

        Behavior on anchors.leftMargin {
            Anim {}
        }
    }

    Row {
        id: headerActionsRow

        visible: root.expanded && root.headerActions
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: root.padding + 2
        anchors.rightMargin: root.inset
        spacing: Tokens.spacing.extraSmall

        Timer {
            id: copyTimer

            interval: 2500
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            visible: !root.redundantSummary
            text: Tr.trMarked(root.modelData.timeStr)
            color: root.critical ? Colours.palette.onSecondaryContainer : Colours.palette.outline
            font: Tokens.font.body.small
        }

        StyledRect {
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 24
            implicitHeight: 24
            radius: Tokens.rounding.full
            color: copyLayer.containsMouse ? Colours.layer(Colours.palette.surfaceContainerHighest, 3) : Qt.alpha(Colours.palette.surfaceContainerHighest, 0.5)

            StateLayer {
                id: copyLayer

                color: Colours.palette.onSurface
                onClicked: {
                    Quickshell.clipboardText = Strings.stripHtml(root.modelData.body);
                    copyTimer.restart();
                }
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: copyTimer.running ? "check" : "content_copy"
                color: copyTimer.running ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                fontStyle: Tokens.font.icon.small
            }
        }

        StyledRect {
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 24
            implicitHeight: 24
            radius: Tokens.rounding.full
            color: closeLayer.containsMouse ? Qt.alpha(Colours.palette.errorContainer, 0.8) : Qt.alpha(Colours.palette.surfaceContainerHighest, 0.5)

            StateLayer {
                id: closeLayer

                color: Colours.palette.onErrorContainer
                onClicked: root.modelData.dismiss()
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: "close"
                color: closeLayer.containsMouse ? Colours.palette.onErrorContainer : Colours.palette.onSurfaceVariant
                fontStyle: Tokens.font.icon.small
            }
        }
    }

    WrappedLoader {
        id: timeStr

        shouldBeActive: root.expanded && !root.single && !root.headerActions
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: root.inset

        sourceComponent: StyledText {
            animate: true
            text: Tr.trMarked(root.modelData.timeStr)
            color: root.critical ? Colours.palette.secondary : Colours.palette.outline
            font: Tokens.font.body.small
        }

        Behavior on anchors.margins {
            Anim {}
        }
    }

    WrappedLoader {
        id: expandedContent

        shouldBeActive: root.expanded
        anchors.top: summary.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: root.inset
        anchors.topMargin: root.redundantSummary ? root.headerHeight + Tokens.spacing.small : Tokens.spacing.extraSmall

        sourceComponent: ExpandedBody {}

        Behavior on anchors.margins {
            Anim {}
        }
    }

    Behavior on implicitHeight {
        Anim {}
    }

    component ExpandedBody: ColumnLayout {
        readonly property alias body: bodyText

        width: parent.width
        spacing: Tokens.spacing.medium

        StyledText {
            id: bodyText

            Layout.fillWidth: true
            animate: root.ready
            textFormat: root.htmlBody ? Text.RichText : (root.markdownBody ? Text.MarkdownText : Text.PlainText)
            text: root.htmlBody ? root.cleanedBody : (root.markdownBody ? String(root.cleanedBody).replace(/(.)\n(?!\n)/g, "$1\n\n") : root.cleanedBody) || Tr.tr("No body here! :/")
            color: root.critical ? Colours.palette.onSecondaryContainer : root.low ? Colours.palette.outline : Colours.palette.onSurfaceVariant
            linkColor: Colours.palette.primary
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere

            onLinkActivated: link => {
                Qt.openUrlExternally(link);
                root.linkActivated();
            }
        }

        NotifActions {
            Layout.fillWidth: true
            notif: root.modelData
            buttonColour: root.buttonColour
            showDefaultButtons: !root.headerActions
        }
    }

    component WrappedLoader: Loader {
        id: comp

        required property bool shouldBeActive

        active: false
        opacity: 0

        // Makes the loader load on the same frame shouldBeActive becomes true, which ensures size is set
        states: State {
            name: "active"
            when: comp.shouldBeActive

            PropertyChanges {
                comp.opacity: 1
                comp.active: true
            }
        }

        transitions: [
            Transition {
                from: ""
                to: "active"

                SequentialAnimation {
                    PropertyAction {
                        property: "active"
                    }
                    Anim {
                        type: Anim.DefaultEffects
                        property: "opacity"
                    }
                }
            },
            Transition {
                from: "active"
                to: ""

                SequentialAnimation {
                    Anim {
                        type: Anim.DefaultEffects
                        property: "opacity"
                    }
                    PropertyAction {
                        property: "active"
                    }
                }
            }
        ]
    }
}
