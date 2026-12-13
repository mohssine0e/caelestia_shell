pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.images
import qs.services

Item {
    id: root

    required property PopoutState popouts
    readonly property MprisPlayer player: Players.active

    implicitWidth: 390
    implicitHeight: layout.implicitHeight + Tokens.padding.large * 2

    Timer {
        running: root.player?.isPlaying ?? false
        interval: 250
        repeat: true
        triggeredOnStart: true
        onTriggered: root.player?.positionChanged()
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            ClipRect {
                Layout.preferredWidth: 78
                Layout.preferredHeight: 78
                radius: Tokens.rounding.medium

                FadeImage {
                    anchors.fill: parent
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                    source: Players.getArtUrl(root.player)

                    Rectangle {
                        anchors.fill: parent
                        color: Colours.palette.m3surfaceContainerHigh
                        opacity: parent.status === Image.Ready ? 0 : 0.9

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "music_note"
                            color: Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.large
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.extraSmall

                StyledText {
                    Layout.fillWidth: true
                    text: root.player?.trackTitle || Tr.tr("Nothing playing")
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.title.medium
                    elide: Text.ElideRight
                    animate: true
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.player?.trackArtist || Tr.tr("Unknown artist")
                    color: Colours.palette.m3primary
                    font: Tokens.font.body.medium
                    elide: Text.ElideRight
                    animate: true
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: !!(root.player?.trackAlbum)
                    text: root.player?.trackAlbum || ""
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                    elide: Text.ElideRight
                    animate: true
                }
            }

            IconButton {
                type: IconButton.Text
                icon: "close"
                implicitWidth: 28
                implicitHeight: 28
                onClicked: {
                    if (root.screenState)
                        root.screenState.mediaPopout = false
                    else
                        root.popouts.hasCurrent = false
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                Layout.preferredWidth: 38
                text: formatTime(root.player?.position ?? 0)
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
                horizontalAlignment: Text.AlignHCenter
            }

            StyledSlider {
                Layout.fillWidth: true
                value: root.player?.length ? Math.max(0, Math.min(1, root.player.position / root.player.length)) : 0
                enabled: (root.player?.canSeek ?? false) && (root.player?.length ?? 0) > 0
                interactionOnMove: false
                onInteraction: value => {
                    if (root.player?.canSeek && root.player?.positionSupported)
                        root.player.position = value * root.player.length
                }
            }

            StyledText {
                Layout.preferredWidth: 38
                text: formatTime(root.player?.length ?? 0)
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
                horizontalAlignment: Text.AlignHCenter
            }
        }

        ButtonRow {
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.extraSmall

            IconButton {
                type: IconButton.Tonal
                icon: "shuffle"
                isRound: true
                checked: root.player?.shuffle ?? false
                disabled: !(root.player?.shuffleSupported ?? false)
                onClicked: {
                    if (root.player) root.player.shuffle = !root.player.shuffle
                }
            }

            IconButton {
                type: IconButton.Tonal
                icon: "skip_previous"
                isRound: true
                disabled: !(root.player?.canGoPrevious ?? false)
                onClicked: root.player?.previous()
            }

            IconButton {
                icon: root.player?.isPlaying ? "pause" : "play_arrow"
                isRound: true
                checked: root.player?.isPlaying ?? false
                fillWidth: true
                font: Tokens.font.icon.large
                disabled: !(root.player?.canTogglePlaying ?? false)
                onClicked: root.player?.togglePlaying()
                implicitWidth: implicitHeight + Tokens.padding.largeIncreased * 2
            }

            IconButton {
                type: IconButton.Tonal
                icon: "skip_next"
                isRound: true
                disabled: !(root.player?.canGoNext ?? false)
                onClicked: root.player?.next()
            }

            IconButton {
                type: IconButton.Tonal
                icon: root.player?.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
                isRound: true
                checked: root.player?.loopState === MprisLoopState.Track || root.player?.loopState === MprisLoopState.Playlist
                disabled: !(root.player?.loopSupported ?? false)
                onClicked: {
                    if (!root.player) return
                    root.player.loopState = root.player.loopState === MprisLoopState.Playlist
                        ? MprisLoopState.None
                        : MprisLoopState.Playlist
                }
            }
        }

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: desktopControls.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surfaceContainerLow

            ColumnLayout {
                id: desktopControls
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.small
                spacing: Tokens.spacing.extraSmall

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    IconTextButton {
                        type: IconTextButton.Text
                        isToggle: true
                        checked: ShellState.forActive()?.lyricsOverlayEnabled ?? true
                        icon: checked ? "lyrics" : "lyrics_off"
                        text: Tr.tr("Lyrics")
                        onClicked: {
                            const state = ShellState.forActive()
                            if (state) state.lyricsOverlayEnabled = !state.lyricsOverlayEnabled
                        }
                    }

                    IconTextButton {
                        type: IconTextButton.Text
                        isToggle: true
                        checked: ShellState.forActive()?.dancingNotesEnabled ?? true
                        icon: "music_note"
                        text: Tr.tr("Dancing")
                        onClicked: {
                            const state = ShellState.forActive()
                            if (state) state.dancingNotesEnabled = !state.dancingNotesEnabled
                        }
                    }

                    IconTextButton {
                        type: IconTextButton.Text
                        isToggle: true
                        checked: ShellState.forActive()?.verticalVisualiserEnabled ?? true
                        icon: "graphic_eq"
                        text: Tr.tr("Bars")
                        onClicked: {
                            const state = ShellState.forActive()
                            if (state) state.verticalVisualiserEnabled = !state.verticalVisualiserEnabled
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    StyledText {
                        text: Tr.tr("Offset")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "remove"
                        disabled: Math.abs(LyricsSource.offset) < 0.001
                        onClicked: LyricsSource.nudgeOffset(-LyricsSource.offsetStep)
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "%1 ms".arg((LyricsSource.offset >= 0 ? "+" : "") + Math.round(LyricsSource.offset * 1000))
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.label.small
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "add"
                        onClicked: LyricsSource.nudgeOffset(LyricsSource.offsetStep)
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "speed"
                        disabled: LyricsSource.timingScale <= 0.65
                        onClicked: LyricsSource.nudgeTimingScale(-LyricsSource.timingScaleStep)
                    }

                    StyledText {
                        text: "%1%".arg(Math.round(LyricsSource.timingScale * 100))
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.label.small
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "speed"
                        disabled: LyricsSource.timingScale >= 1.5
                        onClicked: LyricsSource.nudgeTimingScale(LyricsSource.timingScaleStep)
                    }
                }
            }
        }
    }

    property ScreenState screenState: null

    function formatTime(seconds: real): string {
        const value = Math.max(0, Math.floor(seconds || 0))
        const minutes = Math.floor(value / 60)
        const secs = value % 60
        return "%1:%2".arg(minutes).arg(secs.toString().padStart(2, "0"))
    }
}
