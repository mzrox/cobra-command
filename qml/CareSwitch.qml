// On/off switch for System care. guard: turning OFF needs a second click within 3 s (armed = red).
import QtQuick

Rectangle {
    id: tg
    property bool on: false
    property bool guard: false
    property bool armed: false
    signal toggled(bool want)
    readonly property bool hot: tgMa_hh.hovered
    width: 42; height: 24; radius: 12
    color: armed ? Qt.rgba(1, 0.3, 0.43, tgMa.pressed ? 0.4 : 0.26)
         : on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], tgMa.pressed ? 0.42 : hot ? 0.34 : 0.26)
         : tgMa.pressed ? Qt.rgba(1, 1, 1, 0.14) : hot ? Qt.rgba(1, 1, 1, 0.09) : Qt.rgba(1, 1, 1, 0.05)
    border.width: 1
    border.color: armed ? Qt.rgba(1, 0.3, 0.43, 0.7) : on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : hot ? Qt.rgba(1, 1, 1, 0.16) : c.line
    scale: tgMa.pressed ? 0.95 : 1
    Behavior on color { ColorAnimation { duration: 80 } }
    Behavior on border.color { ColorAnimation { duration: 80 } }
    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
    Rectangle {
        width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter
        x: tg.on ? parent.width - width - 4 : 4
        color: tg.armed ? c.red : tg.on ? c.cyan : tg.hot ? c.soft : c.muted
        Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 80 } }
    }
    Timer { id: disarm; interval: 3000; onTriggered: tg.armed = false }
    HoverHandler { id: tgMa_hh }
    MouseArea {
        id: tgMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (tg.on && tg.guard && !tg.armed) { tg.armed = true; disarm.restart(); return }
            tg.armed = false; tg.toggled(!tg.on)
        }
    }
}
