// Settings section heading: title + one teaching line; trailing actions (default slot).
import QtQuick

Item {
    id: h
    property string title: ""
    property string desc: ""
    property string icon: ""
    default property alias actions: act.data
    width: parent ? parent.width : 400
    implicitHeight: col.implicitHeight + 14
    Column {
        id: col
        anchors { left: parent.left; right: act.left; rightMargin: 16 }
        spacing: 4
        Row {
            spacing: 10
            UiIcon { visible: h.icon !== ""; name: h.icon || "circle"; size: 16; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
            Text { text: h.title; color: t.ink; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        }
        Text { visible: h.desc !== ""; width: parent.width; text: h.desc; color: t.ink3; font.pixelSize: t.fsSmall; wrapMode: Text.Wrap; lineHeight: 1.25 }
    }
    Row { id: act; anchors { right: parent.right; top: parent.top } spacing: 4 }
}
