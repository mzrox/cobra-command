// Thin draggable slider with glyph + value. Emits moved(value) while dragging (throttled).
import QtQuick

Item {
    id: s
    property string glyph
    property real value: 50
    property real to: 100
    property bool dim: false
    signal moved(int v)
    signal glyphClicked()
    height: 30
    property real live: value
    property bool dragging: false
    readonly property bool hot: tma_hh.hovered || dragging
    // after a change, ignore stale polled values for a moment so the knob doesn't snap back
    onValueChanged: if (!dragging && !hold.running) live = value
    Timer { id: hold; interval: 1500; onTriggered: if (!s.dragging) s.live = s.value }
    function commit() { hold.restart(); s.moved(Math.round(s.live)) }
    Text {
        id: g; anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        width: 22; text: s.glyph; color: s.dim ? c.faint : gma_hh.hovered ? c.ice : c.cyan; font.family: c.mono; font.pixelSize: 16
        scale: gma.pressed ? 0.88 : 1
        Behavior on color { ColorAnimation { duration: 70 } }
        Behavior on scale { NumberAnimation { duration: 90 } }
        HoverHandler { id: gma_hh }
        MouseArea { id: gma; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: s.glyphClicked() }
    }
    Item {
        id: track
        anchors { left: g.right; leftMargin: 8; right: val.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
        height: 22
        readonly property real frac: Math.max(0, Math.min(1, s.live / s.to))
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: s.hot ? 8 : 6; radius: height / 2
                    color: Qt.rgba(1, 1, 1, s.hot ? 0.09 : 0.06)
                    Behavior on height { NumberAnimation { duration: 110 } } }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Math.max(height, parent.width * track.frac); height: s.hot ? 8 : 6; radius: height / 2
                    color: s.dim ? c.faint : c.cyan
                    Behavior on height { NumberAnimation { duration: 110 } } }
        Rectangle { x: parent.width * track.frac - width / 2; anchors.verticalCenter: parent.verticalCenter
                    width: s.dragging ? 16 : 14; height: width; radius: width / 2; color: c.ice
                    border.width: s.dragging ? 3 : 0; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5)
                    opacity: s.hot ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    Behavior on width { NumberAnimation { duration: 90 } } }
        HoverHandler { id: tma_hh }
        MouseArea {
            id: tma; anchors.fill: parent; anchors.topMargin: -4; anchors.bottomMargin: -4
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor; preventStealing: true
            function set(x) { s.live = Math.round(Math.max(0, Math.min(1, x / width)) * s.to); throttle.restart() }
            onPressed: (e) => { s.dragging = true; set(e.x) }
            onPositionChanged: (e) => { if (pressed) set(e.x) }
            onReleased: { s.dragging = false; throttle.stop(); s.commit() }
            onCanceled: { s.dragging = false; throttle.stop(); s.commit() }
            property real acc: 0                    // touchpads send many small deltas: 120 = one notch = 5 %
            onWheel: (w) => {
                acc += w.angleDelta.y !== 0 ? w.angleDelta.y : w.angleDelta.x
                const steps = acc > 0 ? Math.floor(acc / 120) : Math.ceil(acc / 120)
                if (steps === 0) return
                acc -= steps * 120
                s.live = Math.max(0, Math.min(s.to, s.live + steps * 5)); s.commit()
            }
        }
        Timer { id: throttle; interval: 90; onTriggered: { hold.restart(); s.moved(Math.round(s.live)) } }
    }
    Text { id: val; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
           width: 38; horizontalAlignment: Text.AlignRight
           text: Math.round(s.live) + "%"; color: s.hot ? c.ice : c.soft; font.family: c.mono; font.pixelSize: 12 }
}
