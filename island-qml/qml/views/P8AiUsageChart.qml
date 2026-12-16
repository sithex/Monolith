pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Multi-provider smooth area chart (one translucent layer per provider, shared y scale).
// Repaints only when data, size, metric or theme change; the hover guide and tooltip are plain items.
Item {
    id: root
    property var buckets: []
    property var providers: []     // [{key,label,...}]
    property string metric: "cost"
    readonly property real gutter: 44
    readonly property real bottomPad: 20
    property int hoverIndex: -1
    readonly property var series: providers.map(p => buckets.map(b => valueOf(b.parts[p.key])))
    readonly property real peak: { let m = 0; for (const s of series) for (const v of s) m = Math.max(m, v); return U.niceMax(m) }
    readonly property var hoverBucket: hoverIndex >= 0 && hoverIndex < buckets.length ? buckets[hoverIndex] : null
    implicitHeight: 230

    function valueOf(a) { return a ? (metric === "tokens" ? a.tokens : (a.cost || 0)) : 0 }
    function fmt(v) { return metric === "tokens" ? F.tok(v) : F.usd(v) }
    function colorOf(key) { return U.providerColor(key) || Qt.alpha(Theme.text, .6) }
    function xAt(i) { return buckets.length < 2 ? plot.width / 2 : i * plot.width / (buckets.length - 1) }
    function yAt(v) { return plot.height - v / peak * plot.height }
    function tooltipRows() {
        const b = hoverBucket
        if (!b) return []
        return providers.map(p => ({ key: p.key, label: p.label, text: metric === "tokens" ? F.tok(b.parts[p.key]?.tokens ?? 0) : U.costText(b.parts[p.key] ?? null) }))
    }
    onSeriesChanged: canvas.requestPaint()
    onPeakChanged: canvas.requestPaint()
    Connections { target: Theme; function onIs_lightChanged() { canvas.requestPaint() } }

    // y gridlines + labels
    Repeater {
        model: [0, 1, 2, 3]
        Item {
            id: grid
            required property int modelData
            readonly property real frac: modelData / 3
            x: 0; width: root.width
            y: plot.y + plot.height * (1 - frac)
            Rectangle { x: root.gutter; width: root.width - root.gutter; height: 1; color: Theme.v_track }
            P8Text {
                x: 0; width: root.gutter - 8; y: -height / 2
                horizontalAlignment: Text.AlignRight
                font.pixelSize: 10; muted: true
                text: grid.modelData === 0 ? '0' : root.fmt(root.peak * grid.frac)
            }
        }
    }
    Item {
        id: plot
        x: root.gutter; y: 0
        width: root.width - root.gutter
        height: root.height - root.bottomPad
        Canvas {
            id: canvas
            anchors.fill: parent
            renderTarget: Canvas.Image
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const n = root.buckets.length
                if (n < 1) return
                const w = width, h = height
                for (let si = 0; si < root.series.length; si++) {
                    const s = root.series[si]
                    const col = Qt.color(root.colorOf(root.providers[si].key))
                    const pts = s.map((v, i) => [root.xAt(i), root.yAt(v)])
                    const path = () => {
                        ctx.beginPath()
                        ctx.moveTo(pts[0][0], pts[0][1])
                        for (let i = 0; i < pts.length - 1; i++) {
                            const p0 = pts[Math.max(0, i - 1)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[Math.min(pts.length - 1, i + 2)]
                            // Catmull-Rom → bezier, y clamped so smoothing never dips below the baseline
                            const c1y = Math.min(h, Math.max(0, p1[1] + (p2[1] - p0[1]) / 6))
                            const c2y = Math.min(h, Math.max(0, p2[1] - (p3[1] - p1[1]) / 6))
                            ctx.bezierCurveTo(p1[0] + (p2[0] - p0[0]) / 6, c1y, p2[0] - (p3[0] - p1[0]) / 6, c2y, p2[0], p2[1])
                        }
                    }
                    path()
                    ctx.lineTo(pts[pts.length - 1][0], h)
                    ctx.lineTo(pts[0][0], h)
                    ctx.closePath()
                    ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, .22)
                    ctx.fill()
                    path()
                    ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, .95)
                    ctx.lineWidth = 1.25
                    ctx.stroke()
                }
            }
        }
        Rectangle {
            visible: root.hoverBucket !== null
            x: root.xAt(root.hoverIndex) - .5; width: 1; height: plot.height
            color: Qt.alpha(Theme.text, .35)
        }
        Repeater {
            model: root.hoverBucket ? root.providers : []
            Rectangle {
                required property var modelData
                required property int index
                width: 6; height: 6; radius: 3
                color: root.colorOf(modelData.key)
                x: root.xAt(root.hoverIndex) - 3
                y: root.yAt(root.series[index][root.hoverIndex] ?? 0) - 3
            }
        }
        MouseArea {
            id: hit
            objectName: 'aiChartHover'
            anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: m => root.hoverIndex = root.buckets.length < 2 ? 0
                : Math.max(0, Math.min(root.buckets.length - 1, Math.round(m.x / plot.width * (root.buckets.length - 1))))
            onExited: root.hoverIndex = -1
        }
        // Instant tooltip: no delay, no fade.
        Rectangle {
            id: tip
            objectName: 'aiChartTooltip'
            visible: root.hoverBucket !== null
            readonly property real anchorX: root.hoverBucket ? root.xAt(root.hoverIndex) : 0
            x: anchorX + 12 + width > plot.width ? Math.max(0, anchorX - 12 - width) : anchorX + 12
            y: 4
            width: tipCol.implicitWidth + 20
            height: tipCol.implicitHeight + 16
            radius: 10
            color: Theme.background
            border.width: 0.5; border.color: Theme.v_stroke_hi
            Column {
                id: tipCol
                x: 10; y: 8
                spacing: 3
                P8Text { text: root.hoverBucket ? root.hoverBucket.label : ''; font.pixelSize: 11; muted: true }
                Repeater {
                    model: root.tooltipRows()
                    Row {
                        required property var modelData
                        spacing: 6
                        Rectangle { width: 7; height: 7; radius: 3.5; y: 4; color: root.colorOf(parent.modelData.key) }
                        P8Text { text: parent.modelData.label + '  ' + parent.modelData.text; font.pixelSize: 12 }
                    }
                }
                P8Text {
                    visible: root.providers.length > 1
                    font.pixelSize: 12; font.weight: Font.DemiBold
                    text: root.hoverBucket ? 'Total  ' + (root.metric === 'tokens' ? F.tok(root.hoverBucket.total.tokens) : U.costText(root.hoverBucket.total)) : ''
                }
            }
        }
    }
    // sparse x labels
    Repeater {
        model: {
            const n = root.buckets.length, out = []
            if (n < 1) return out
            if (n > 24) {
                // long ranges: five evenly spaced labels, the last one on the end date
                for (let k = 0; k <= 4; k++) out.push(Math.round(k * (n - 1) / 4))
                return out
            }
            const step = n <= 7 ? 1 : 6
            for (let i = 0; i < n; i += step) out.push(i)
            return out
        }
        P8Text {
            required property int modelData
            font.pixelSize: 10; muted: true
            text: root.buckets[modelData]?.label ?? ''
            x: Math.max(root.gutter - 4, Math.min(root.width - width, root.gutter + root.xAt(modelData) - width / 2))
            y: root.height - height
        }
    }
}
