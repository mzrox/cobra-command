import QtQuick

Rectangle {
    property alias text: ct.text
    property color tint: c.cyan
    width: ct.width + 14; height: 20; radius: 10
    color: Qt.rgba(tint.r, tint.g, tint.b, 0.12)
    Text { id: ct; anchors.centerIn: parent; color: parent.tint; font.family: c.mono; font.pixelSize: 11 }
}
