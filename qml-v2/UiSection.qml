// Section header: title, optional muted count/subtitle, trailing actions (default slot).
import QtQuick

Item {
    id: sec
    property string title: ""
    property string count: ""
    property string subtitle: ""
    default property alias actions: act.data
    implicitHeight: 32
    Row {
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        spacing: 8
        Text { text: sec.title; color: t.ink; font.family: t.sans; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold
               anchors.verticalCenter: parent.verticalCenter }
        Text { visible: sec.count !== ""; text: sec.count; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsBody
               font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
        Text { visible: sec.subtitle !== "" && width > 24; text: sec.subtitle; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall
               elide: Text.ElideRight; width: Math.max(0, Math.min(implicitWidth, sec.width - act.width - 24 - x))
               anchors.verticalCenter: parent.verticalCenter }
    }
    Row { id: act; anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 4 }
}
