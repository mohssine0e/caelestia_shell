pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Components
import Caelestia.Config
import Caelestia.Models
import Caelestia.Scheme
import qs.components.controls
import qs.utils

ButtonRow {
    id: root

    required property NotifData notif
    required property color buttonColour
    property bool showDefaultButtons: true

    readonly property color fillColour: notif.urgency === NotifData.Critical ? Colours.palette.secondary : buttonColour
    readonly property color buttonTextColour: notif.urgency === NotifData.Critical ? Colours.palette.onSecondary : Colours.palette.onSurfaceVariant

    spacing: Tokens.spacing.extraSmall

    IconButton {
        visible: root.showDefaultButtons
        isRound: true
        shapeMorph: true
        fillWidth: true
        inactiveColour: root.fillColour
        inactiveOnColour: root.buttonTextColour
        icon: "close"
        padding: Tokens.padding.extraSmall
        onClicked: root.notif.dismiss()
    }

    IconButton {
        visible: root.showDefaultButtons
        isRound: true
        shapeMorph: true
        fillWidth: true
        inactiveColour: root.fillColour
        inactiveOnColour: root.buttonTextColour
        icon: copyTimer.running ? "inventory" : "content_copy"
        padding: Tokens.padding.extraSmall
        onClicked: {
            Quickshell.clipboardText = Strings.stripHtml(root.notif.body);
            copyTimer.restart();
        }
        label.animate: true

        Timer {
            id: copyTimer

            interval: 3000
        }
    }
}
