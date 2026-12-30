// Quick-toggle tile
import QtQuick

Rectangle {
    id: t
    property string glyph
    property string label
    property string sub: ""
    property bool on: false
    property bool avail: true
    signal clicked()
    radius: 12
    opacity: avail ? 1 : 0.4
    readonly property bool down: ma.pressed && ma_hh.hovered
    color: on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], down ? 0.24 : ma_hh.hovered ? 0.19 : 0.14)
       : down ? Qt.rgba(1, 1, 1, 0.08) : ma_hh.hovered ? c.raised : Qt.rgba(1, 1, 1, 0.025)
    border.width: 1
    border.color: on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : ma_hh.hovered ? Qt.rgba(1, 1, 1, 0.12) : c.line
    scale: down ? 0.97 : 1
    Behavior on color { ColorAnimation { duration: 80 } }
    Behavior on border.color { ColorAnimation { duration: 80 } }
    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
    Behavior on opacity { NumberAnimation { duration: 150 } }
    Text { id: gl; anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
           text: t.glyph; color: t.on ? c.cyan : ma_hh.hovered ? c.soft : c.muted; font.family: c.mono; font.pixelSize: 17
           Behavior on color { ColorAnimation { duration: 80 } } }
    Column {
        anchors { left: gl.right; leftMargin: 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 2
        Text { width: parent.width; text: t.label; color: t.on ? c.ice : c.soft; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 12; font.weight: Font.Medium }
        Text { width: parent.width; visible: text !== ""; text: t.sub; color: t.on ? c.cyan : c.faint; elide: Text.ElideRight; font.family: c.mono; font.pixelSize: 10 }
    }
    HoverHandler { id: ma_hh }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: t.avail ? Qt.PointingHandCursor : Qt.ArrowCursor; enabled: t.avail; onClicked: t.clicked() }
}
