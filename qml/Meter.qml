// Label · value · thin bar
import QtQuick

Item {
    id: m
    property string label
    property string value
    property real pct: 0           // 0..100
    property color tint: pct > 85 ? c.red : pct > 65 ? c.amber : c.cyan
    height: 34
    Text { id: l; text: m.label; color: c.muted; font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.5 }
    Text { anchors.right: parent.right; anchors.baseline: l.baseline; text: m.value; color: c.soft; font.family: c.mono; font.pixelSize: 12 }
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
        height: 5; radius: 2.5; color: Qt.rgba(1, 1, 1, 0.05)
        Rectangle { width: parent.width * Math.max(0, Math.min(1, m.pct / 100)); height: parent.height; radius: 2.5; color: m.tint
                    Behavior on width { enabled: m.visible; NumberAnimation { duration: 400; easing.type: Easing.OutCubic } } }   // no ticking in hidden views
    }
}
