pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Models
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls

StyledRect {
    id: root

    required property NotifGroup group
    required property Flickable container
    required property bool expanded
    property bool history: false
    property bool expandable: true
    property int baseSurface: 0
    property int baseLayer: baseSurface

    readonly property list<var> notifs: [...group.notifs]
    readonly property bool single: notifs.length === 1
    readonly property alias rowPressed: notifList.rowPressed
    readonly property list<color> surfaces: [Colours.palette.surfaceContainer, Colours.palette.surfaceContainerHigh, Colours.palette.surfaceContainerHighest]
    readonly property bool redundantTopSummary: {
        const top = notifs[0];
        if (!top)
            return false;
        const sum = String(top.summary ?? "").trim().toLowerCase();
        const app = String(top.appName ?? "").trim().toLowerCase();
        return sum.length === 0 || sum === app;
    }
    readonly property int maxExpandedListHeight: {
        const headerTotal = Math.max(TokenConfig.sizes.notifs.image, header.implicitHeight) + Tokens.spacing.small + 20;
        return Math.max(180, (root.container?.height ?? 500) - headerTotal);
    }
    readonly property int expandedListHeight: Math.min(notifList.layoutHeight, maxExpandedListHeight)
    readonly property int nonAnimHeight: {
        const headerHeight = header.implicitHeight + (expanded ? Tokens.spacing.extraSmall : 0);
        const listHeight = expanded ? expandedListHeight : notifList.layoutHeight;
        const columnHeight = headerHeight + listHeight;
        return Math.round(Math.max(TokenConfig.sizes.notifs.image, columnHeight) + Tokens.padding.medium * 2);
    }

    signal requestExpand(expand: bool)
    signal swiped(notif: NotifData)
    signal linkActivated(notif: NotifData)

    function surface(offset: int, layer: int): color {
        return Colours.layer(surfaces[Math.min(baseSurface + offset, surfaces.length - 1)], baseLayer + layer);
    }

    Component.onCompleted: group.ref(this)

    anchors.left: parent?.left
    anchors.right: parent?.right
    implicitHeight: nonAnimHeight

    clip: true
    radius: Tokens.rounding.large
    color: group.urgency === NotifData.Critical && (single || !expanded) ? Colours.palette.secondaryContainer : surface(0, 1)
    border.width: 1
    border.color: group.urgency === NotifData.Critical ? Qt.alpha(Colours.palette.error, 0.5) : Qt.alpha(Colours.palette.outlineVariant, 0.7)

    Behavior on implicitHeight {
        Anim {}
    }

    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.medium

        spacing: Tokens.spacing.medium

        NotifAvatar {
            Layout.alignment: Qt.AlignLeft | Qt.AlignTop
            Layout.topMargin: root.expanded && !root.single ? header.implicitHeight + Tokens.spacing.extraSmall + Tokens.padding.extraSmall : 0
            owner: root.expanded ? root.notifs[0] ?? root.group : root.group
            image: root.expanded ? root.notifs[0]?.image ?? "" : root.group.image
            icon: root.expanded ? root.notifs[0]?.appIcon ?? "" : root.group.icon
            urgency: root.expanded ? root.notifs[0]?.urgency ?? NotifData.Normal : root.group.urgency
            lowFillColour: root.surface(2, 2)
            summary: root.notifs[0]?.summary ?? ""
            progress: (root.notifs[0]?.progress ?? -1) / 100

            Behavior on Layout.topMargin {
                Anim {}
            }
        }

        Column {
            Layout.fillWidth: true
            spacing: root.expanded ? Tokens.spacing.extraSmall : 0

            Behavior on spacing {
                Anim {}
            }

            NotifGroupHeader {
                id: header

                anchors.left: parent.left
                anchors.right: parent.right
                history: root.history
                appName: root.group.appName
                hiddenSummary: root.redundantTopSummary
                single: root.single
                timeStr: root.notifs[0]?.timeStr ?? ""
                count: root.notifs.length
                urgency: root.group.urgency
                pillColour: root.surface(1, 2)
                expandable: root.expandable
                expanded: root.expanded
                onToggle: root.requestExpand(!root.expanded)
            }

            StyledFlickable {
                id: notifScroll

                width: parent.width
                height: root.expanded ? root.expandedListHeight : notifList.layoutHeight

                clip: root.expanded
                interactive: root.expanded && notifList.layoutHeight > height
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                contentWidth: width
                contentHeight: notifList.implicitHeight

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: notifScroll
                    visible: notifScroll.interactive
                }

                NotifGroupList {
                    id: notifList

                    width: notifScroll.width
                    history: root.history
                    notifs: root.notifs
                    expanded: root.expanded
                    single: root.single
                    headerHeight: header.implicitHeight
                    headerTitleWidth: header.titleWidth
                    expandable: root.expandable
                    container: root.expanded ? notifScroll : root.container
                    itemColour: root.surface(1, 2)
                    avatarColour: root.surface(2, 2)
                    buttonColour: root.surface(2, 3)
                    headerActions: true
                    onRequestExpand: expand => root.requestExpand(expand)
                    onSwiped: notif => root.swiped(notif)
                    onLinkActivated: notif => root.linkActivated(notif)
                }
            }
        }
    }
}
