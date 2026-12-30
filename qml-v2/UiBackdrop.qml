// Content-plane backdrop: faint hairline grid + a soft signal light in one corner. Drawn once per resize — no idle cost.
import QtQuick
import QtQuick.Shapes

Item {
    id: bd
    anchors.fill: parent
    Canvas {
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"); c.reset()
            c.strokeStyle = Qt.alpha(t.ink, .028); c.lineWidth = 1
            for (let x = 0.5; x < width; x += 32) { c.beginPath(); c.moveTo(x, 0); c.lineTo(x, height); c.stroke() }
            for (let y = 0.5; y < height; y += 32) { c.beginPath(); c.moveTo(0, y); c.lineTo(width, y); c.stroke() }
        }
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 0; strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: bd.width * 0.92; centerY: -bd.height * 0.08; focalX: centerX; focalY: centerY
                centerRadius: Math.max(bd.width, bd.height) * 0.55; focalRadius: 0
                GradientStop { position: 0; color: Qt.alpha(t.accent, .10) }
                GradientStop { position: 0.45; color: Qt.alpha(t.accent, .03) }
                GradientStop { position: 1; color: "transparent" }
            }
            PathRectangle { x: 0; y: 0; width: bd.width; height: bd.height }
        }
    }
}
