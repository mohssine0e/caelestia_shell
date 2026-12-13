pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import M3Shapes
import Caelestia
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.widgets
import qs.services

Item {
    id: root

    readonly property real centerX: width / 2
    readonly property real centerY: height / 2
    readonly property real spacing: Tokens.spacing.smaller
    readonly property real maxMagnitude: 34
    property bool showBars: true
    implicitWidth: cover.implicitWidth + (spacing + maxMagnitude) * 2
    implicitHeight: cover.implicitHeight + (spacing + maxMagnitude) * 2

    ServiceRef {
        service: Audio.cava
    }

    Shape {
        anchors.fill: parent
        asynchronous: true
        preferredRendererType: Shape.CurveRenderer
        data: bars.instances
        opacity: root.showBars ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            CAnim {}
        }
    }

    Variants {
        id: bars

        model: Array.from({
            length: GlobalConfig.services.visualiserBars
        }, (_, i) => i)

        ShapePath {
            id: bar

            required property int modelData
            // Baseline 0.12 keeps bars visibly longer even at low volume
            readonly property real value: Math.max(0.12, Math.min(1, Audio.cava.values[modelData]))

            readonly property real angle: modelData * 2 * Math.PI / GlobalConfig.services.visualiserBars
            readonly property real dist: shapeEdgeDist + value * root.maxMagnitude
            readonly property real shapeEdgeDist: {
                CUtils.dependency(cover.shape.rotation);
                const sDist = cover.shape.distanceAtAngle(modelData * 360 / GlobalConfig.services.visualiserBars + 90);
                return sDist + root.spacing + strokeWidth / 2;
            }
            readonly property real cos: Math.cos(angle)
            readonly property real sin: Math.sin(angle)

            asynchronous: true
            capStyle: Tokens.rounding.scale === 0 ? ShapePath.SquareCap : ShapePath.RoundCap
            strokeWidth: Math.max(2.5, 320 / GlobalConfig.services.visualiserBars - Tokens.spacing.small / 4)
            strokeColor: Colours.palette.m3primary

            startX: root.centerX + shapeEdgeDist * cos
            startY: root.centerY + shapeEdgeDist * sin

            PathLine {
                x: root.centerX + bar.dist * bar.cos
                y: root.centerY + bar.dist * bar.sin
            }

            Behavior on strokeColor {
                CAnim {}
            }
        }
    }

    CoverArt {
        id: cover

        anchors.centerIn: parent
        shape.shape: MaterialShape.Cookie9Sided
        implicitWidth: Math.round(Tokens.sizes.dashboard.mediaCoverArtSize * 0.85)
        implicitHeight: Math.round(Tokens.sizes.dashboard.mediaCoverArtSize * 0.85)
    }
}