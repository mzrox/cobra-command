// Live marker: small dot with a soft halo + glow (Work/Clipboard). pulse = breathing while something is in progress.
import QtQuick
import QtQuick.Effects

Item {
    id: gd
    property color tone: t.accent
    property bool glow: true
    property bool ring: false                               // hollow ring around (e.g. "down")
    property bool pulse: false
    property int size: 8
    width: size + 6; height: size + 6
    RectangularShadow { visible: gd.glow; anchors.centerIn: parent; width: gd.size; height: gd.size; radius: gd.size / 2
                        blur: 10; spread: 1; color: Qt.alpha(gd.tone, .75) }
    Rectangle { visible: gd.glow; anchors.centerIn: parent; width: gd.size + 8; height: width; radius: width / 2; color: Qt.alpha(gd.tone, .18) }
    Rectangle { visible: gd.ring; anchors.centerIn: parent; width: gd.size + 8; height: width; radius: width / 2; color: "transparent"
                border.width: 1; border.color: Qt.alpha(gd.tone, .55) }
    Rectangle { id: core; anchors.centerIn: parent; width: gd.size; height: gd.size; radius: gd.size / 2; color: gd.tone }
    SequentialAnimation on opacity {
        running: gd.pulse && gd.visible && !cfg.reduceMotion; loops: Animation.Infinite
        onRunningChanged: if (!running) gd.opacity = 1
        NumberAnimation { to: 0.35; duration: 520; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1; duration: 520; easing.type: Easing.InOutSine }
    }
}
