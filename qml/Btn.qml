// Pill button. danger + confirm: first click arms (turns red), second click fires.
import QtQuick

Rectangle {
    id: b
    property string text: ""
    property string glyph: ""
    property bool danger: false
    property bool confirm: false
    property bool active: false
    property bool armed: false
    property int fontSize: 12
    readonly property bool hovered: ma_hh.hovered
    readonly property bool down: ma.pressed && ma_hh.hovered
    signal clicked()
    implicitWidth: row.implicitWidth + 24; implicitHeight: 30
    radius: height / 2
    color: armed ? Qt.rgba(1, 0.3, 0.43, down ? 0.32 : 0.22)
         : active ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], down ? 0.26 : hovered ? 0.22 : 0.16)
         : down ? Qt.rgba(1, 1, 1, 0.12)
         : hovered ? (danger ? Qt.rgba(1, 0.3, 0.43, 0.10) : Qt.rgba(1, 1, 1, 0.07)) : Qt.rgba(1, 1, 1, 0.03)
    border.width: 1
    border.color: armed ? Qt.rgba(1, 0.3, 0.43, 0.6) : active ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], hovered ? 0.7 : 0.5)
                : hovered ? (danger ? Qt.rgba(1, 0.3, 0.43, 0.4) : Qt.rgba(1, 1, 1, 0.14)) : c.line
    scale: down ? 0.96 : 1
    Behavior on color { ColorAnimation { duration: 70 } }
    Behavior on border.color { ColorAnimation { duration: 70 } }
    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 7
        Text { visible: b.glyph !== ""; text: b.glyph; color: b.armed || (b.danger && b.hovered) ? c.red : b.active ? c.cyan : b.hovered ? c.ice : c.soft
               font.family: c.mono; font.pixelSize: b.fontSize + 2; anchors.verticalCenter: parent.verticalCenter
               Behavior on color { ColorAnimation { duration: 70 } } }
        Text { visible: b.text !== ""; text: b.armed ? "sure?" : b.text; color: b.armed ? c.red : b.active ? c.cyan : b.hovered ? c.ice : c.soft
               font.family: c.sans; font.pixelSize: b.fontSize; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter
               Behavior on color { ColorAnimation { duration: 70 } } }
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
}
