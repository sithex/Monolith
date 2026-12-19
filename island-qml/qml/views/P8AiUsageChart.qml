pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Multi-provider area chart: one translucent layer per provider (overlapping, shared y scale), vertical
// gradient fill, 1.5 px strokes, monotone cubic interpolation (never overshoots a peak or dips below 0),
// faint dashed gridlines, three sparse x labels. Repaints only when data, size, metric or theme change;
// the hover guide and tooltip are plain items (instant, no animation).
Item {
    id: root
    property var buckets: []
    property var providers: []     // [{key,label,...}]
    property string metric: "cost"
    readonly property real gutter: 38
    readonly property real bottomPad: 20
    property int hoverIndex: -1
    readonly property var series: providers.map(p => buckets.map(b => valueOf(b.parts[p.key])))
    readonly property real rawPeak: { let m = 0; for (const s of series) for (const v of s) m = Math.max(m, v); return m }
    readonly property real step: niceStep(rawPeak)
    // ticks/peak read rawPeak directly, never `step`: QML re-evaluates bindings one by one, and a tick count computed
    // from a stale step (new peak / old step) once created hundreds of thousands of labels on a metric switch.
    readonly property int ticks: rawPeak > 0 ? Math.max(1, Math.min(8, Math.ceil(rawPeak / niceStep(rawPeak) - 1e-9))) : 1
    readonly property real peak: niceStep(rawPeak) * ticks
    readonly property var hoverBucket: hoverIndex >= 0 && hoverIndex < buckets.length ? buckets[hoverIndex] : null
    implicitHeight: 170

    // 1/2/2.5/5 x 10^n step giving 3-5 gridlines
    function niceStep(raw) {
        if (!(raw > 0)) return 1
        const t = raw / 4, mag = Math.pow(10, Math.floor(Math.log(t) / Math.LN10)), f = t / mag
        return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10) * mag
    }
    function valueOf(a) { return a ? (metric === "tokens" ? (a.tokens || 0) : (a.cost || 0)) : 0 }   // never NaN: a NaN property notifies on every write
    function fmt(v) { return metric === "tokens" ? F.tok(v) : (v >= 100 ? '$' + Math.round(v) : v >= 10 || v === Math.round(v) ? '$' + v.toFixed(0) : '$' + v.toFixed(2)) }
    function colorOf(key) { return U.providerColor(key, Theme.is_light) ?? Qt.alpha(Theme.text, .55) }
    function xAt(i) { return buckets.length < 2 ? plot.width / 2 : i * plot.width / (buckets.length - 1) }
    function yAt(v) { return plot.height - v / peak * plot.height }
    function tooltipRows() {
        const b = hoverBucket
        if (!b) return []
        return providers.map(p => ({ key: p.key, label: p.label, text: metric === "tokens" ? F.tok(b.parts[p.key]?.tokens ?? 0) : U.costText(b.parts[p.key] ?? null) }))
    }
    /** Fritsch-Carlson monotone tangents (slopes per unit x) for points ys at uniform spacing 1. */
    function tangents(ys) {
        const n = ys.length, d = [], m = []
        for (let i = 0; i < n - 1; i++) d.push(ys[i + 1] - ys[i])
        for (let i = 0; i < n; i++) m.push(i === 0 ? (d[0] ?? 0) : i === n - 1 ? d[n - 2] : (d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2))
        for (let i = 0; i < n - 1; i++) {
            if (d[i] === 0) { m[i] = 0; m[i + 1] = 0; continue }
            const a = m[i] / d[i], b = m[i + 1] / d[i], r = a * a + b * b
            if (r > 9) { const t = 3 / Math.sqrt(r); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i] }
        }
        return m
    }
    Timer { id: paintDebounce; objectName: "aiChartPaintDebounce"; interval: 32; onTriggered: canvas.requestPaint() }
    onSeriesChanged: canvas.requestPaint()
    onPeakChanged: canvas.requestPaint()
    Connections { target: Theme; function onIs_lightChanged() { canvas.requestPaint() } }

    // y labels (gridlines are dashed lines painted in the canvas)
    Repeater {
        model: root.ticks + 1
        P8AiText {
            id: ylab
            required property int index
            x: 0; width: root.gutter - 8
            y: plot.y + root.yAt(root.step * index) - height / 2
            horizontalAlignment: Text.AlignRight
            font.pixelSize: 10; dim: true; num: true
            text: index === 0 ? '0' : root.fmt(root.step * index)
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
            // Resizes (the island opening animates its width) repaint once after they settle; data/theme repaints are immediate.
            onWidthChanged: paintDebounce.restart()
            onHeightChanged: paintDebounce.restart()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                if (!visible || width <= 0 || height <= 0) return
                const ctx = getContext("2d")
                ctx.reset()
                const w = width, h = height
                // dashed gridlines, solid baseline
                ctx.lineWidth = 1
                for (let k = 0; k <= root.ticks; k++) {
                    const y = Math.round(root.yAt(root.step * k)) + .5
                    ctx.beginPath()
                    ctx.strokeStyle = Qt.alpha(Theme.text, k === 0 ? .16 : .07)
                    ctx.setLineDash(k === 0 ? [] : [3, 3])
                    ctx.moveTo(0, y); ctx.lineTo(w, y); ctx.stroke()
                }
                ctx.setLineDash([])
                const n = root.buckets.length
                if (n < 1) return
                for (let si = root.series.length - 1; si >= 0; si--) {
                    const s = root.series[si]
                    if (!s.some(v => v > 0)) continue
                    const col = Qt.color(root.colorOf(root.providers[si].key))
                    const ys = s.map(v => root.yAt(v))
                    const xs = s.map((v, i) => root.xAt(i))
                    const m = root.tangents(ys)
                    const path = () => {
                        ctx.beginPath()
                        ctx.moveTo(xs[0], ys[0])
                        for (let i = 0; i < n - 1; i++) {
                            const dx = (xs[i + 1] - xs[i]) / 3
                            // m is per bucket; one bucket = 3 * dx pixels, so the control offset is m * 1/3
                            ctx.bezierCurveTo(xs[i] + dx, ys[i] + m[i] / 3, xs[i + 1] - dx, ys[i + 1] - m[i + 1] / 3, xs[i + 1], ys[i + 1])
                        }
                    }
                    if (n > 1) {
                        path()
                        ctx.lineTo(xs[n - 1], h); ctx.lineTo(xs[0], h); ctx.closePath()
                        const g = ctx.createLinearGradient(0, 0, 0, h)
                        g.addColorStop(0, Qt.rgba(col.r, col.g, col.b, .34))
                        g.addColorStop(1, Qt.rgba(col.r, col.g, col.b, 0))
                        ctx.fillStyle = g
                        ctx.fill()
                        path()
                        ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, .95)
                        ctx.lineWidth = 1.5
                        ctx.lineJoin = "round"; ctx.lineCap = "round"
                        ctx.stroke()
                    }
                }
            }
        }
        Rectangle {
            visible: root.hoverBucket !== null
            x: root.xAt(root.hoverIndex) - .5; width: 1; height: plot.height
            color: Qt.alpha(Theme.text, .3)
        }
        Repeater {
            model: root.hoverBucket ? root.providers : []
            Rectangle {
                required property var modelData
                required property int index
                visible: (root.series[index]?.[root.hoverIndex] ?? 0) > 0
                width: 7; height: 7; radius: 3.5
                color: root.colorOf(modelData.key)
                border.width: 1.5; border.color: Theme.background
                x: root.xAt(root.hoverIndex) - 3.5
                y: root.yAt(root.series[index]?.[root.hoverIndex] ?? 0) - 3.5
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
            radius: 8
            color: Qt.alpha(Theme.background, .96)
            border.width: 1; border.color: Qt.alpha(Theme.text, .14)
            Column {
                id: tipCol
                x: 10; y: 8
                spacing: 3
                P8AiText { text: root.hoverBucket ? root.hoverBucket.label : ''; font.pixelSize: 11; dim: true }
                Repeater {
                    model: root.tooltipRows()
                    Row {
                        required property var modelData
                        spacing: 6
                        P8ProviderIcon { provider: parent.modelData.key; size: 10; anchors.verticalCenter: parent.verticalCenter }
                        P8AiText { text: parent.modelData.label; font.pixelSize: 12; muted: true }
                        P8AiText { text: parent.modelData.text; font.pixelSize: 12; num: true }
                    }
                }
                P8AiText {
                    visible: root.providers.length > 1
                    font.pixelSize: 12; font.weight: Font.DemiBold; num: true
                    text: root.hoverBucket ? 'Total  ' + (root.metric === 'tokens' ? F.tok(root.hoverBucket.total.tokens) : U.costText(root.hoverBucket.total)) : ''
                }
            }
        }
    }
    // three sparse x labels: start / middle / end
    Repeater {
        model: root.buckets.length < 1 ? [] : root.buckets.length === 1 ? [0] : root.buckets.length === 2 ? [0, 1] : [0, Math.round((root.buckets.length - 1) / 2), root.buckets.length - 1]
        P8AiText {
            required property int modelData
            font.pixelSize: 10; dim: true; font.letterSpacing: .4
            text: (root.buckets[modelData]?.axis ?? root.buckets[modelData]?.label ?? '').toUpperCase()
            x: Math.max(root.gutter - 4, Math.min(root.width - width, root.gutter + root.xAt(modelData) - width / 2))
            y: root.height - height
        }
    }
}
