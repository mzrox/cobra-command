// Pill group for sub-views. model: [["key","Label","icon"(opt), badge(opt)], …]; current: key
import QtQuick

Rectangle {
    id: sg
    property var model: []
    property string current: ""
    signal picked(string key)
    implicitHeight: 34; implicitWidth: row.implicitWidth + 6
    radius: t.r3; color: Qt.alpha(t.ink, .04)
    Row {
        id: row; anchors.centerIn: parent; spacing: 2
        Repeater {
            model: sg.model
            Rectangle {
                id: seg
                required property var modelData
                readonly property bool cur: sg.current === modelData[0]
                height: 28; width: lab.implicitWidth + (ico.visible ? 22 : 0) + (bdg.visible ? bdg.width + 6 : 0) + 24
                radius: t.r2
                color: cur ? t.raised : sh.hovered ? Qt.alpha(t.ink, .05) : "transparent"
                Behavior on color { ColorAnimation { duration: t.fast } }
                Row {
                    anchors.centerIn: parent; spacing: 6
                    UiIcon { id: ico; visible: !!seg.modelData[2]; name: seg.modelData[2] || "circle"; size: 14
                             color: seg.cur ? t.ink : t.ink3; anchors.verticalCenter: parent.verticalCenter }
                    Text { id: lab; text: seg.modelData[1]; color: seg.cur ? t.ink : sh.hovered ? t.ink2 : t.ink3
                           font.family: t.sans; font.pixelSize: t.fsBody; font.weight: seg.cur ? Font.Medium : Font.Normal
                           anchors.verticalCenter: parent.verticalCenter }
                    UiBadge { id: bdg; visible: !!seg.modelData[3]; text: String(seg.modelData[3] || ""); tone: "accent"; anchors.verticalCenter: parent.verticalCenter }
                }
                HoverHandler { id: sh; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; onClicked: sg.picked(seg.modelData[0]) }
            }
        }
    }
}
