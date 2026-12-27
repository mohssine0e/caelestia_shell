pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

Rectangle {
    id: root

    required property var diagram
    property bool expanded: false
    property real zoomLevel: 1.0
    function zoomPx(base): int { return Math.round(base * root.zoomLevel); }
    readonly property color lineColor: Qt.alpha(Colours.palette.m3primary, 0.7)
    readonly property real nodeHeight: zoomPx(48)
    readonly property real nodeWidth: Math.max(zoomPx(82), Math.min(zoomPx(168),
        (width - zoomPx(32)) / Math.max(1, (diagram.layers || []).length) - zoomPx(16)))
    readonly property real graphHeight: zoomPx(24) + maxLayerSize() * zoomPx(76)
    readonly property var nodeLayout: {
        const currentDiagram = diagram
        const currentWidth = width
        const currentNodeWidth = nodeWidth
        return buildLayout(currentDiagram, currentWidth, currentNodeWidth)
    }

    function maxLayerSize(): int {
        let count = 1
        for (const layer of diagram.layers || []) count = Math.max(count, layer.length)
        return count
    }

    function buildLayout(data, availableWidth, computedNodeWidth): var {
        const labels = ({})
        for (const node of data.nodes || []) labels[node.id] = String(node.label || node.id)
        const result = []
        const columnWidth = (availableWidth - zoomPx(24)) / Math.max(1, (data.layers || []).length)
        for (let row = 0; row < (data.layers || []).length; row++) {
            const layer = data.layers[row]
            if (!layer || !layer.length) continue
            const left = zoomPx(12) + row * columnWidth + (columnWidth - computedNodeWidth) / 2
            const top = zoomPx(12) + (maxLayerSize() - layer.length) * zoomPx(38)
            for (let col = 0; col < layer.length; col++) {
                const id = String(layer[col])
                if (labels[id]) result.push({ id: id, label: labels[id],
                    x: left, y: top + col * zoomPx(76) })
            }
        }
        return result
    }

    function findNode(id): var {
        for (const node of nodeLayout) if (node.id === id) return node
        return null
    }

    width: parent?.width ?? 0
    implicitHeight: zoomPx(42) + (expanded ? graphHeight + (caption.visible ? caption.implicitHeight + zoomPx(14) : 0) : 0)
    radius: Tokens.rounding.small
    color: Colours.palette.m3surfaceContainerLow
    border.width: 1
    border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.65)

    RowLayout {
        id: header
        x: zoomPx(11)
        y: zoomPx(7)
        width: root.width - zoomPx(22)
        height: zoomPx(28)
        spacing: 8

        MaterialIcon {
            text: "account_tree"
            color: Colours.palette.m3primary
            fontStyle: Tokens.font.icon.size(zoomPx(16)).build()
        }
        StyledText {
            Layout.fillWidth: true
            text: root.diagram.title || qsTr("Diagram")
            color: Colours.palette.m3onSurface
            font: Qt.font({ family: Tokens.font.label.medium.family, pixelSize: zoomPx(13),
                weight: Font.DemiBold })
            elide: Text.ElideRight
        }
        MaterialIcon {
            text: root.expanded ? "expand_less" : "expand_more"
            color: Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.size(zoomPx(16)).build()
        }
    }
    MouseArea {
        anchors.left: header.left
        anchors.right: header.right
        anchors.top: header.top
        anchors.bottom: header.bottom
        cursorShape: Qt.PointingHandCursor
        onClicked: root.expanded = !root.expanded
    }

    Item {
        id: graph
        x: zoomPx(8)
        y: zoomPx(40)
        width: root.width - zoomPx(16)
        height: root.graphHeight
        visible: root.expanded
        clip: true

        Canvas {
            id: connectors
            anchors.fill: parent
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = root.lineColor.toString()
                ctx.fillStyle = root.lineColor.toString()
                ctx.lineWidth = 1.5 * root.zoomLevel
                ctx.lineCap = "round"
                const edges = root.diagram.edges || []
                for (const edge of edges) {
                    const source = root.findNode(edge.from)
                    const target = root.findNode(edge.to)
                    if (!source || !target) continue
                    const outgoing = edges.filter(item => item.from === edge.from)
                        .sort((a, b) => (root.findNode(a.to)?.y || 0) - (root.findNode(b.to)?.y || 0))
                    const incoming = edges.filter(item => item.to === edge.to)
                        .sort((a, b) => (root.findNode(a.from)?.y || 0) - (root.findNode(b.from)?.y || 0))
                    const x1 = source.x + root.nodeWidth
                    const y1 = source.y + root.nodeHeight * (outgoing.indexOf(edge) + 1) / (outgoing.length + 1)
                    const x2 = target.x
                    const y2 = target.y + root.nodeHeight * (incoming.indexOf(edge) + 1) / (incoming.length + 1)
                    ctx.beginPath()
                    ctx.moveTo(x1, y1)
                    if (x2 > x1 + 12) {
                        const bend = Math.max(12, (x2 - x1) * 0.42)
                        ctx.bezierCurveTo(x1 + bend, y1, x2 - bend, y2, x2 - 4, y2)
                    } else {
                        const above = Math.max(4, Math.min(source.y, target.y) - 16)
                        ctx.lineTo(x1 + 12, y1)
                        ctx.lineTo(x1 + 12, above)
                        ctx.lineTo(x2 - 12, above)
                        ctx.lineTo(x2 - 12, y2)
                        ctx.lineTo(x2 - 4, y2)
                    }
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.moveTo(x2 - 1, y2)
                    ctx.lineTo(x2 - 8, y2 - 4)
                    ctx.lineTo(x2 - 8, y2 + 4)
                    ctx.closePath()
                    ctx.fill()
                }
            }
            onWidthChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            Connections {
                target: root
                function onNodeLayoutChanged(): void { connectors.requestPaint() }
                function onLineColorChanged(): void { connectors.requestPaint() }
            }
        }

        Repeater {
            model: root.nodeLayout
            delegate: Rectangle {
                id: nodePill
                required property var modelData
                x: modelData.x
                y: modelData.y
                width: root.nodeWidth
                height: root.nodeHeight
                radius: Tokens.rounding.small
                color: Colours.palette.m3surfaceContainerHigh
                border.width: 1
                border.color: Qt.alpha(Colours.palette.m3primary, 0.55)
                StyledText {
                    anchors.fill: parent
                    anchors.margins: zoomPx(5)
                    text: nodePill.modelData.label
                    color: Colours.palette.m3onSurface
                    font: Qt.font({ family: Tokens.font.label.small.family, pixelSize: zoomPx(12),
                        weight: Font.Medium })
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    StyledText {
        id: caption
        x: zoomPx(11)
        y: graph.y + graph.height + zoomPx(1)
        width: root.width - zoomPx(22)
        visible: root.expanded && !!root.diagram.caption
        text: root.diagram.caption || ""
        color: Colours.palette.m3onSurfaceVariant
        font: Qt.font({ family: Tokens.font.body.small.family, pixelSize: zoomPx(12) })
        wrapMode: Text.WordWrap
    }
}
