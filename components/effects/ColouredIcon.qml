pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import Caelestia.Multimedia

IconImage {
    id: root

    required property color colour

    // Load on the GUI thread: Quickshell's image://icon provider calls QIcon::pixmap,
    // which crashes in the pixmap reader thread on Qt 6.12 (quickshell #1028, #1436).
    asynchronous: false

    layer.enabled: true
    layer.effect: Colouriser {
        sourceColor: analyser.dominantColour
        colorizationColor: root.colour

        VisualAnalyser {
            id: analyser

            source: root.source
        }
    }
}
