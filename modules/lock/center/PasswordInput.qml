pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import M3Shapes
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.lock

StyledRect {
    id: root

    required property real centerScale
    required property int centerWidth
    required property var lock

    property string lastKnownLayout: "EN"
    readonly property string layoutCode: {
        const full = (Hypr.kbLayoutFull || "").toLowerCase();
        const code = (Hypr.kbLayout || "").toLowerCase();
        if (full.includes("english") || code === "us" || code === "en" || code === "gb")
            return lastKnownLayout = "EN";
        if (full.includes("arabic") || code === "ara" || code === "ar" || code === "ma")
            return lastKnownLayout = "AR";
        if (full.includes("french") || code === "fr")
            return lastKnownLayout = "FR";
        if (full.includes("spanish") || code === "es")
            return lastKnownLayout = "ES";
        if (full.includes("german") || code === "de")
            return lastKnownLayout = "DE";
        if (code && code !== "??" && code.length >= 2)
            return lastKnownLayout = code.slice(0, 2).toUpperCase();
        return lastKnownLayout;
    }

    // Live state from every keyboard, so no single device (or a stale local
    // toggle) can leave the badge stuck. Some setups route keys through a
    // virtual keyboard (e.g. keyd) that reports the lock state late or not at all.
    readonly property bool isCapsLockOn: Hypr.capsLock || Hypr.devices.keyboards.some(kb => kb.capsLock)

    implicitWidth: {
        const baseW = Math.round(centerWidth * 0.85);
        const minW = inputField.placeholderWidth + iconWrapper.implicitWidth + enterButton.implicitWidth + kbLayoutBadge.implicitWidth + (isCapsLockOn ? Math.round(enterButton.implicitHeight * 0.85) + input.spacing : 0) + input.spacing * 4 + Tokens.padding.medium * 2;
        return Math.max(baseW, minW);
    }
    implicitHeight: input.implicitHeight + Tokens.padding.small

    color: Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.full
    border.width: 1.5
    // Red only while the password is actually wrong (not for caps lock).
    readonly property bool authError: root.lock.pam.state === Pam.Failed || root.lock.pam.state === Pam.Error || root.lock.pam.state === Pam.MaxTries
    border.color: shakeAnim.running || root.authError ? Colours.palette.m3error : Qt.alpha(Colours.palette.m3outlineVariant, 0.15)

    Behavior on border.color {
        CAnim {}
    }

    transform: Translate {
        id: shakeTranslate
    }

    SequentialAnimation {
        id: shakeAnim

        NumberAnimation {
            target: shakeTranslate
            property: "x"
            to: -10
            duration: 45
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: shakeTranslate
            property: "x"
            to: 10
            duration: 45
            easing.type: Easing.InOutQuad
        }
        NumberAnimation {
            target: shakeTranslate
            property: "x"
            to: -7
            duration: 45
            easing.type: Easing.InOutQuad
        }
        NumberAnimation {
            target: shakeTranslate
            property: "x"
            to: 7
            duration: 45
            easing.type: Easing.InOutQuad
        }
        NumberAnimation {
            target: shakeTranslate
            property: "x"
            to: -3
            duration: 45
            easing.type: Easing.InOutQuad
        }
        NumberAnimation {
            target: shakeTranslate
            property: "x"
            to: 0
            duration: 45
            easing.type: Easing.OutQuad
        }
    }

    Connections {
        target: root.lock.pam
        function onFlashMsg(): void {
            shakeAnim.restart();
        }
    }

    Timer {
        id: capslockRefresh

        interval: 120
        repeat: false
        onTriggered: Hypr.extras.refreshDevices()
    }

    focus: true
    onActiveFocusChanged: {
        if (!activeFocus)
            forceActiveFocus();
    }

    Keys.onPressed: event => {
        if (root.lock.unlocking)
            return;

        if (event.key === Qt.Key_Escape) {
            if (root.lock.pam.pendingShutdown) {
                root.lock.pam.pendingShutdown = false;
                event.accepted = true;
                return;
            }
        }

        if (event.key === Qt.Key_CapsLock) {
            // Re-read device state after the compositor has processed the toggle.
            capslockRefresh.restart();
            Hypr.dispatch("global caelestia:refreshDevices");
        }

        // Direct media shortcut handling on lockscreen (SUPER+END for play/pause, SUPER+SHIFT+END for stop - only these two)
        if (event.modifiers & Qt.MetaModifier) {
            if (event.key === Qt.Key_End) {
                if (event.modifiers & Qt.ShiftModifier) {
                    if (Players.active)
                        Players.stop(Players.active);
                    else
                        Quickshell.execDetached(["playerctl", "stop"]);
                } else {
                    if (Players.active?.canTogglePlaying)
                        Players.active.togglePlaying();
                    else
                        Quickshell.execDetached(["playerctl", "play-pause"]);
                }
                event.accepted = true;
                return;
            }
        }

        if (event.key === Qt.Key_MediaPlay || event.key === Qt.Key_MediaPause || event.key === Qt.Key_MediaTogglePlayPause) {
            if (Players.active?.canTogglePlaying)
                Players.active.togglePlaying();
            else
                Quickshell.execDetached(["playerctl", "play-pause"]);
            event.accepted = true;
            return;
        } else if (event.key === Qt.Key_MediaNext) {
            if (Players.active?.canGoNext)
                Players.active.next();
            else
                Quickshell.execDetached(["playerctl", "next"]);
            event.accepted = true;
            return;
        } else if (event.key === Qt.Key_MediaPrevious) {
            if (Players.active?.canGoPrevious)
                Players.active.previous();
            else
                Quickshell.execDetached(["playerctl", "previous"]);
            event.accepted = true;
            return;
        } else if (event.key === Qt.Key_MediaStop) {
            if (Players.active)
                Players.stop(Players.active);
            else
                Quickshell.execDetached(["playerctl", "stop"]);
            event.accepted = true;
            return;
        }

        if (event.key === Qt.Key_Enter || event.key === Qt.Key_Return)
            inputField.placeholder.animate = false;

        root.lock.pam.handleKey(event);
    }

    Behavior on implicitWidth {
        Anim {}
    }

    StateLayer {
        hoverEnabled: false
        cursorShape: Qt.IBeamCursor
        onClicked: parent.forceActiveFocus()
    }

    RowLayout {
        id: input

        anchors.fill: parent
        anchors.margins: Tokens.padding.extraSmall
        spacing: Tokens.spacing.small

        Item {
            id: iconWrapper

            Layout.fillHeight: true
            implicitWidth: height

            // Face-auth feedback, driven by the Pam face context.
            readonly property var facePam: root.lock.pam.face
            readonly property bool faceActive: root.lock.pam.face.active
            readonly property bool faceFailed: {
                const s = root.lock.pam.face.state;
                return s === Pam.Failed || s === Pam.Error;
            }
            readonly property bool faceCanRetry: root.lock.pam.face.canAttempt && !root.lock.pam.face.active
            // All face attempts for this lock session have been spent.
            readonly property bool faceExhausted: root.lock.pam.face.enabled && root.lock.pam.face.tries >= GlobalConfig.lock.maxFaceAuthTries
            // Attempt dots appear once a scan has run, so the idle lock screen
            // stays quiet until the count is actually worth knowing.
            readonly property bool showFaceDots: !iconWrapper.faceActive && root.lock.pam.face.enabled && root.lock.pam.face.tries > 0

            transform: Translate {
                id: iconShake
            }

            // A failed scan shakes the icon instead of only changing the input
            // border, so the reason is visible at the point the user is looking.
            SequentialAnimation {
                id: faceShakeAnim

                NumberAnimation {
                    target: iconShake
                    property: "x"
                    to: -5
                    duration: 40
                    easing.type: Easing.OutQuad
                }
                NumberAnimation {
                    target: iconShake
                    property: "x"
                    to: 5
                    duration: 40
                    easing.type: Easing.InOutQuad
                }
                NumberAnimation {
                    target: iconShake
                    property: "x"
                    to: -3
                    duration: 40
                    easing.type: Easing.InOutQuad
                }
                NumberAnimation {
                    target: iconShake
                    property: "x"
                    to: 3
                    duration: 40
                    easing.type: Easing.InOutQuad
                }
                NumberAnimation {
                    target: iconShake
                    property: "x"
                    to: 0
                    duration: 40
                    easing.type: Easing.OutQuad
                }
            }

            Connections {
                target: root.lock.pam.face

                function onStateChanged(): void {
                    const s = root.lock.pam.face.state;
                    if (s === Pam.Failed || s === Pam.Error || s === Pam.MaxTries)
                        faceShakeAnim.restart();
                }
            }

            StyledRect {
                id: biometricPulse

                anchors.centerIn: parent
                implicitWidth: parent.height
                implicitHeight: parent.height
                radius: Tokens.rounding.full
                color: Colours.palette.m3primary
                visible: (root.lock.pam.fprint.active || root.lock.pam.face.active) && !root.lock.pam.passwd.active

                SequentialAnimation on scale {
                    running: biometricPulse.visible
                    loops: Animation.Infinite
                    NumberAnimation {
                        from: 0.9
                        to: 1.25
                        duration: 800
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        from: 1.25
                        to: 0.9
                        duration: 800
                        easing.type: Easing.InOutSine
                    }
                }

                SequentialAnimation on opacity {
                    running: biometricPulse.visible
                    loops: Animation.Infinite
                    NumberAnimation {
                        from: 0.28
                        to: 0.05
                        duration: 800
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        from: 0.05
                        to: 0.28
                        duration: 800
                        easing.type: Easing.InOutSine
                    }
                }
            }

            // Keep the face icon visible while a scan runs so it can animate;
            // only a password check needs the generic loading indicator.
            AnimLoader {
                anchors.centerIn: parent
                // Lift the glyph when the attempt dots are showing beneath it.
                anchors.verticalCenterOffset: sourceComponent === iconComp ? (faceDots.visible ? -2 : 1) : 0
                sourceComp: root.lock.pam.passwd.active ? loadingComp : iconComp
            }

            // One dot per allowed face attempt, dimming as they are spent.
            Row {
                id: faceDots

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                spacing: 2
                visible: iconWrapper.showFaceDots

                Repeater {
                    model: GlobalConfig.lock.maxFaceAuthTries

                    Rectangle {
                        required property int index

                        readonly property int remaining: GlobalConfig.lock.maxFaceAuthTries - root.lock.pam.face.tries

                        width: 3
                        height: 3
                        radius: 1.5
                        color: index < remaining ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.5)
                    }
                }
            }

            Component {
                id: iconComp

                MaterialIcon {
                    animate: true
                    text: {
                        if (iconWrapper.faceActive || iconWrapper.faceExhausted)
                            return "face";
                        if (root.lock.pam.fprint.tries >= GlobalConfig.lock.maxFprintTries) {
                            if (root.lock.pam.face.canAttempt)
                                return "face";
                            return "fingerprint_off";
                        }
                        if (root.lock.pam.fprint.active)
                            return "fingerprint";
                        if (root.lock.pam.face.canAttempt)
                            return "face";
                        return "lock";
                    }
                    color: {
                        if (iconWrapper.faceFailed)
                            return Colours.palette.error;
                        if (iconWrapper.faceActive)
                            return Colours.palette.primary;
                        if (iconWrapper.faceExhausted)
                            return Colours.palette.outlineVariant;
                        if (!root.lock.pam.face.canAttempt && root.lock.pam.fprint.tries >= GlobalConfig.lock.maxFprintTries)
                            return Colours.palette.error;
                        return Colours.palette.onSurfaceVariant;
                    }
                    // Spent attempts read as unavailable rather than broken.
                    opacity: iconWrapper.faceExhausted && !iconWrapper.faceActive ? 0.4 : 1
                    fontStyle: Tokens.font.icon.builders.medium.scale(root.centerScale).build()
                    fill: text === "face"

                    // Breathe while the IR camera is scanning.
                    SequentialAnimation on scale {
                        running: iconWrapper.faceActive
                        loops: Animation.Infinite
                        NumberAnimation {
                            from: 1.0
                            to: 1.12
                            duration: 700
                            easing.type: Easing.InOutSine
                        }
                        NumberAnimation {
                            from: 1.12
                            to: 1.0
                            duration: 700
                            easing.type: Easing.InOutSine
                        }
                    }
                }
            }

            Component {
                id: loadingComp

                LoadingIndicator {
                    implicitSize: iconWrapper.height - Tokens.padding.small * 2
                }
            }

            // Click to retry the face scan. The auto-trigger runs once per lock,
            // so this is the only way back in after a failed attempt.
            StateLayer {
                anchors.fill: parent
                // A few pixels of invisible slack: the visual icon is only
                // about 24 px square, which is a cramped click target.
                anchors.margins: -4
                radius: Tokens.rounding.full
                disabled: !iconWrapper.faceCanRetry
                showHoverBackground: iconWrapper.faceCanRetry

                onClicked: {
                    if (!iconWrapper.faceCanRetry)
                        return;
                    root.lock.pam.face.start();
                }
            }
        }

        InputField {
            id: inputField

            Layout.fillWidth: true
            Layout.fillHeight: true

            centerScale: root.centerScale
            pam: root.lock.pam
        }

        StyledRect {
            id: capsLockBadge

            visible: root.isCapsLockOn
            Layout.alignment: Qt.AlignVCenter
            implicitHeight: Math.round(enterButton.implicitHeight * 0.85)
            implicitWidth: visible ? implicitHeight : 0
            radius: Tokens.rounding.full
            color: Colours.palette.m3tertiaryContainer

            opacity: visible ? 1 : 0
            scale: visible ? 1 : 0.85

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
            Behavior on scale {
                Anim {
                    type: Anim.FastSpatial
                }
            }
            Behavior on implicitWidth {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: "keyboard_capslock"
                color: Colours.palette.m3onTertiaryContainer
                fontStyle: Tokens.font.icon.builders.small.scale(root.centerScale * 0.9).build()
            }
        }

        StyledRect {
            id: kbLayoutBadge

            Layout.alignment: Qt.AlignVCenter
            implicitHeight: Math.round(enterButton.implicitHeight * 0.85)
            implicitWidth: Math.max(implicitHeight, kbText.implicitWidth + Tokens.padding.small * 2)
            radius: Tokens.rounding.full
            color: kbMouse.containsMouse ? Colours.layer(Colours.palette.m3surfaceContainerHighest, 2) : Colours.tPalette.m3surfaceContainerHigh

            Behavior on color {
                CAnim {}
            }

            StyledText {
                id: kbText
                anchors.centerIn: parent
                text: root.layoutCode
                color: kbMouse.containsMouse ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.builders.medium.scale(root.centerScale * 0.9).weight(Font.Bold).build()

                Behavior on color {
                    CAnim {}
                }
            }

            MouseArea {
                id: kbMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"]);
                }
            }
        }

        Item {
            id: enterButton

            implicitWidth: implicitHeight
            implicitHeight: {
                const h = enterIcon.implicitHeight + Tokens.padding.extraSmall * 2;
                return h % 2 === 0 ? h : h + 1;
            }

            MaterialShape {
                anchors.fill: parent

                color: root.lock.pam.pendingShutdown ? (root.lock.pam.buffer ? Colours.palette.error : Colours.palette.errorContainer) : (root.lock.pam.buffer ? Colours.palette.primary : Colours.layer(Colours.palette.surfaceContainerHigh, 2))
                shape: root.lock.pam.pendingShutdown ? MaterialShape.Cookie4Sided : (root.lock.pam.buffer ? MaterialShape.Arrow : MaterialShape.Circle)
                scale: !root.lock.pam.buffer ? 1 : mouse.pressed ? 0.6 : mouse.containsMouse ? 0.8 : 0.7
                rotation: 90

                Behavior on scale {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on color {
                    CAnim {}
                }

                MouseArea {
                    id: mouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: root.lock.pam.buffer ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.lock.pam.buffer && root.lock.pam.passwd.start()
                }
            }

            MaterialIcon {
                id: enterIcon

                anchors.centerIn: parent
                text: root.lock.pam.pendingShutdown ? "power_settings_new" : "arrow_forward"
                color: root.lock.pam.pendingShutdown ? Colours.palette.onErrorContainer : Colours.palette.onSurfaceVariant
                fontStyle: Tokens.font.icon.builders.medium.scale(root.centerScale * 1.2).build()
                opacity: root.lock.pam.buffer ? 0 : 1

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }
    }
}
