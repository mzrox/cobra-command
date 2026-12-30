// Attachment tile: image thumbnail or document chip. Click opens it; removable → small × in the corner.
import QtQuick

Rectangle {
    id: ft
    property var file: ({})
    property bool removable: false
    signal remove()
    readonly property bool img: !!file.image
    width: img ? 96 : Math.min(col.implicitWidth + 46 + (removable ? 22 : 0), 260)
    height: img ? 72 : 44
    radius: t.r3
    color: hh.hovered ? Qt.lighter(t.raised, 1.1) : t.raised
    border.width: 1; border.color: hh.hovered ? Qt.alpha(t.accent, .45) : t.line
    clip: true
    Behavior on color { ColorAnimation { duration: t.fast } }
    Image {
        visible: ft.img; anchors { fill: parent; margins: 1 }
        source: ft.img ? "file://" + ft.file.path : ""
        fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 192
    }
    UiIcon { visible: !ft.img; x: 12; anchors.verticalCenter: parent.verticalCenter; name: "file-text"; size: 18; color: t.ink3 }
    Column {
        id: col
        visible: !ft.img
        x: 38; anchors.verticalCenter: parent.verticalCenter; spacing: 1
        Text { text: ft.file.name || ""; color: t.ink; font.family: t.sans; font.pixelSize: t.fsSmall
               width: Math.min(implicitWidth, 180); elide: Text.ElideMiddle }
        Text { text: ft.file.size || "document"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
    }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    MouseArea { anchors.fill: parent; onClicked: Qt.openUrlExternally("file://" + ft.file.path) }
    UiTooltip { target: ft; text: ft.file.name || ""; shown: hh.hovered && ft.img }
    Rectangle {
        visible: ft.removable
        anchors { right: parent.right; top: parent.top; margins: 4 }
        width: 20; height: 20; radius: 10
        color: xh.hovered ? t.danger : Qt.alpha(t.bg, .80)
        UiIcon { anchors.centerIn: parent; name: "x"; size: 12; color: xh.hovered ? t.onAccent : t.ink }
        HoverHandler { id: xh; cursorShape: Qt.PointingHandCursor }
        MouseArea { anchors.fill: parent; onClicked: ft.remove() }
    }
}
