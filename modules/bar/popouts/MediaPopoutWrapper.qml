pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ScreenState screenState
    readonly property bool shouldBeActive: screenState.mediaPopout

    property real offsetScale: shouldBeActive ? 0 : 1

    visible: offsetScale < 1
    opacity: 1 - offsetScale
    anchors.bottomMargin: (-implicitHeight - 5) * offsetScale
    implicitWidth: content.item?.implicitWidth ?? 390
    implicitHeight: content.item?.implicitHeight ?? 286

    Behavior on offsetScale {
        Anim {}
    }

    HoverHandler {
        id: hover
    }

    Timer {
        id: leaveTimer
        interval: 2000
        repeat: false
        running: root.shouldBeActive && !hover.hovered
        onTriggered: root.screenState.mediaPopout = false
    }

    onShouldBeActiveChanged: {
        if (shouldBeActive)
            leaveTimer.stop()
    }

    Loader {
        id: content

        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        active: root.shouldBeActive || root.visible

        sourceComponent: StyledRect {
            implicitWidth: 390
            implicitHeight: cardLayout.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.extraLarge
            color: Colours.palette.m3surfaceContainer

            MediaPopout {
                id: cardLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.small
                popouts: null
                screenState: root.screenState
            }
        }
    }
}
