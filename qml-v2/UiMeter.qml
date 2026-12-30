// 4 px track with fill.
import QtQuick

Rectangle {
    id: m
    property real pct: 0
    property color tone: t.ink2
    implicitWidth: 120; height: 4; radius: 2
    color: Qt.alpha(t.ink, .07)
    Rectangle {
        height: parent.height; radius: 2; color: m.tone
        width: parent.width * Math.max(0, Math.min(1, m.pct / 100))
        Behavior on width { enabled: m.visible && !cfg.reduceMotion; NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
    }
}
