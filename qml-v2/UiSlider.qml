// Horizontal slider with leading icon and value readout. moved(v) is throttled while dragging.
import QtQuick

Item {
    id: s
    property string icon: ""
    property real value: 0                                 // 0..100
    property real live: value
    property bool dim: false
    property bool dragging: ma.pressed
    signal moved(int v)
    signal iconClicked()
    implicitHeight: 28; implicitWidth: 200
    onValueChanged: if (!dragging) live = value
    UiIconButton { id: ic; visible: s.icon !== ""; icon: s.icon; box: 28; iconSize: 15; tint: s.dim ? t.ink4 : t.ink2
                   anchors { left: parent.left; verticalCenter: parent.verticalCenter } onClicked: s.iconClicked() }
    Item {
        id: track
        anchors { left: ic.visible ? ic.right : parent.left; leftMargin: ic.visible ? 8 : 0; right: val.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
        height: 20
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: Qt.alpha(t.ink, .08) }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; height: 4; radius: 2; width: parent.width * s.live / 100
                    color: s.dim ? t.ink4 : (hh.hovered || ma.pressed ? t.ink : t.ink2) }
        Rectangle {
            x: parent.width * s.live / 100 - width / 2; anchors.verticalCenter: parent.verticalCenter
            width: hh.hovered || ma.pressed ? 14 : 10; height: width; radius: width / 2; color: t.ink
            Behavior on width { NumberAnimation { duration: t.fast } }
        }
        HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
        MouseArea {
            id: ma; anchors.fill: parent; anchors.margins: -6
            function setAt(x) { s.live = Math.max(0, Math.min(100, Math.round((x - 6) / track.width * 100))); throttle.restart() }
            onPressed: (m) => setAt(m.x)
            onPositionChanged: (m) => { if (pressed) setAt(m.x) }
            onReleased: { throttle.stop(); s.moved(Math.round(s.live)) }
            onWheel: (w) => { s.live = Math.max(0, Math.min(100, s.live + (w.angleDelta.y > 0 ? 5 : -5))); s.moved(Math.round(s.live)) }
        }
        Timer { id: throttle; interval: 90; onTriggered: s.moved(Math.round(s.live)) }
    }
    Text { id: val; width: 34; horizontalAlignment: Text.AlignRight; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
           text: Math.round(s.live) + "%"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
}
