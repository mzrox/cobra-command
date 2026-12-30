// Icon from a theme name, absolute path, "mime:/path" or "emoji:🙂".
import QtQuick

Item {
    id: ai
    property string name: ""
    property int size: 24
    width: size; height: size
    readonly property bool isEmoji: name.startsWith("emoji:")
    Image {
        anchors.fill: parent
        visible: !ai.isEmoji && ai.name !== ""
        source: !ai.isEmoji && ai.name !== "" ? "image://icon/" + ai.name : ""
        sourceSize: Qt.size(ai.size * 2, ai.size * 2)
        asynchronous: true; smooth: true; mipmap: true
        fillMode: Image.PreserveAspectFit
    }
    Text {
        anchors.centerIn: parent
        visible: ai.isEmoji
        text: ai.isEmoji ? ai.name.slice(6) : ""
        font.pixelSize: Math.round(ai.size * 0.85)
    }
}
