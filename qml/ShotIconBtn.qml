// Round icon button for the screenshot gallery (hover actions + preview bar). confirm: first click arms (red), second fires.
import QtQuick
import QtQuick.Controls.Basic

Rectangle {
    id: b
    property int cp: 0
    property string tip: ""
    property bool danger: false
    property bool confirm: false
    property bool armed: false
    property bool dark: false                 // sits on top of an image: needs an opaque backdrop
    property int size: 28
    readonly property bool hovered: ma_hh.hovered
    signal clicked()
    width: size; height: size; radius: size / 2
    color: armed ? Qt.rgba(1, 0.3, 0.43, ma.pressed ? 0.45 : 0.32)
         : ma.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.32)
         : hovered ? (danger ? Qt.rgba(1, 0.3, 0.43, 0.22) : Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.22))
         : dark ? Qt.rgba(0.03, 0.05, 0.07, 0.78) : Qt.rgba(1, 1, 1, 0.04)
    border.width: 1
    border.color: armed ? Qt.rgba(1, 0.3, 0.43, 0.7) : hovered ? (danger ? Qt.rgba(1, 0.3, 0.43, 0.55) : Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.55))
                : dark ? Qt.rgba(1, 1, 1, 0.10) : c.line
    scale: ma.pressed ? 0.92 : 1
    Behavior on color { ColorAnimation { duration: 70 } }
    Behavior on border.color { ColorAnimation { duration: 70 } }
    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
    Text {
        anchors.centerIn: parent
        text: String.fromCodePoint(b.cp)
        color: b.armed || (b.danger && b.hovered) ? c.red : b.hovered ? c.ice : c.soft
        font.family: c.mono; font.pixelSize: Math.round(b.size * 0.5)
        Behavior on color { ColorAnimation { duration: 70 } }
    }
    Timer { id: disarm; interval: 3000; onTriggered: b.armed = false }
    HoverHandler { id: ma_hh }
    MouseArea {
        id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (b.confirm && !b.armed) { b.armed = true; disarm.restart(); return }
            b.armed = false; b.clicked()
        }
    }
    ToolTip.visible: hovered && tip !== ""; ToolTip.delay: 450; ToolTip.text: armed ? "click again to confirm" : tip
}
