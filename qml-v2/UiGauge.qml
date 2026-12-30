// Ring gauge with tick marks (instrument). Repaints only when value/size change — zero idle cost.
import QtQuick

Item {
    id: g
    property real value: 0                                 // 0..1
    property color tone: t.accent
    property bool live: false                              // glow when live
    property int ticks: 60
    property real thickness: 3
    implicitWidth: 120; implicitHeight: 120
    onValueChanged: cv.requestPaint()
    onToneChanged: cv.requestPaint()
    onLiveChanged: cv.requestPaint()
    Canvas {
        id: cv
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"); c.reset()
            const w = width, h = height, cx = w / 2, cy = h / 2, R = Math.min(w, h) / 2 - 2
            // tick ring
            for (let i = 0; i < g.ticks; i++) {
                const a = -Math.PI / 2 + i / g.ticks * Math.PI * 2, major = i % 5 === 0
                const r1 = R - (major ? 9 : 6), r2 = R - 2
                const on = i / g.ticks <= g.value && g.value > 0
                c.strokeStyle = on ? g.tone : Qt.alpha(t.ink, major ? .22 : .10)
                c.lineWidth = major ? 1.6 : 1
                c.beginPath(); c.moveTo(cx + Math.cos(a) * r1, cy + Math.sin(a) * r1); c.lineTo(cx + Math.cos(a) * r2, cy + Math.sin(a) * r2); c.stroke()
            }
            // inner track + arc
            const ri = R - 16
            c.lineWidth = g.thickness; c.strokeStyle = Qt.alpha(t.ink, .06)
            c.beginPath(); c.arc(cx, cy, ri, 0, Math.PI * 2); c.stroke()
            if (g.value > 0) {
                if (g.live) { c.shadowColor = Qt.alpha(g.tone, .7); c.shadowBlur = 12 }
                c.strokeStyle = g.tone; c.lineCap = "round"
                c.beginPath(); c.arc(cx, cy, ri, -Math.PI / 2, -Math.PI / 2 + g.value * Math.PI * 2); c.stroke()
            }
        }
    }
}
