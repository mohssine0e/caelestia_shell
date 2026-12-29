pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Caelestia
import Caelestia.Components
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services

Item {
    id: root

    required property ShellScreen screen
    required property Item wallpaper

    readonly property var screenState: ShellState.forScreen(root.screen)
    readonly property bool musicVisualizerEnabled: root.screenState?.musicVisualizerEnabled ?? true
    readonly property bool hasToplevels: !(Hypr.monitorFor(screen)?.activeWorkspace?.toplevels?.values.every(t => t.lastIpcObject?.floating) ?? true)
    readonly property bool isMusicPlaying: Players.active ? Players.active.isPlaying : false
    readonly property bool shouldBeActive: Config.background.visualiser.enabled && root.musicVisualizerEnabled && (!Config.background.visualiser.autoHide || !root.hasToplevels) && root.isMusicPlaying
    property real offset: shouldBeActive ? 0 : screen.height * 0.2
    readonly property bool useBlur: opacity > 0 && Config.background.visualiser.blur

    opacity: shouldBeActive ? 1 : 0

    Loader {
        asynchronous: true
        anchors.fill: parent
        active: root.useBlur

        sourceComponent: MultiEffect {
            source: root.wallpaper
            maskSource: wrapper
            maskEnabled: true
            blurEnabled: true
            blur: 1
            blurMax: 32
            autoPaddingEnabled: false
        }
    }

    Item {
        id: wrapper

        anchors.fill: parent
        layer.enabled: root.useBlur

        Loader {
            asynchronous: true
            anchors.fill: parent
            anchors.topMargin: root.offset
            anchors.bottomMargin: -root.offset

            active: root.opacity > 0

            sourceComponent: Item {
                ServiceRef {
                    service: Audio.cava
                }

                VisualiserBars {
                    id: bars

                    // Older plugins reserve the top 60% of their own texture.
                    // New ones paint only the strip the bars actually occupy.
                    readonly property bool nativeCompression: "compression" in bars
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Config.border.thickness
                    height: Math.max(0, parent.height - 2 * Config.border.thickness) * (nativeCompression ? 0.4 : 1)
                    Component.onCompleted: {
                        if (nativeCompression)
                            bars.compression = 0.45;
                    }

                    // Soft-knee compression: keeps quiet detail responsive while preventing
                    // initial Cava autosens bursts (> 1.0) from flat-topping at the ceiling.
                    values: {
                        const raw = Audio.cava.values;
                        if (nativeCompression)
                            return raw;
                        const out = new Array(raw.length);
                        for (let i = 0; i < raw.length; i++) {
                            const v = Math.max(0, raw[i] ?? 0);
                            out[i] = v / (1.0 + v * 0.45);
                        }
                        return out;
                    }
                    primaryColor: Qt.alpha(Colours.palette.m3inversePrimary, 0.85)
                    secondaryColor: Qt.alpha(Colours.palette.m3primaryContainer, 0.35)
                    rounding: Tokens.rounding.medium * Config.background.visualiser.rounding
                    spacing: 3 * Config.background.visualiser.spacing
                    centerGap: Config.background.visualiser.centerGap
                    animationDuration: Tokens.anim.durations.normal
                }

                FrameAnimation {
                    running: root.opacity > 0 && !bars.settled
                    onTriggered: bars.advance(frameTime)
                }
            }
        }
    }

    Behavior on offset {
        Anim {}
    }

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }
}
