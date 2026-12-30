// Keycap for shortcuts: UiKbd { keys: "Ctrl K" }
import QtQuick

Row {
    property string keys: ""
    spacing: 3
    Repeater {
        model: parent.keys.split(" ").filter(k => k !== "")
        Rectangle {
            required property string modelData
            height: 20; width: Math.max(20, kt.implicitWidth + 10); radius: t.r1
            color: Qt.alpha(t.ink, .06); border.width: 1; border.color: t.line
            Text { id: kt; anchors.centerIn: parent; text: parent.modelData; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
        }
    }
}
