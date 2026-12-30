import QtQuick
import QtQuick.Controls.Basic

Rectangle {
    id: p
    property string label
    property string glyph
    property int count: -1
    property string action: ""
    property string actionTip: ""
    property bool flat: false
    signal actionClicked()
    default property alias content: body.data
    radius: 14
    color: c.panel
    border.width: 1; border.color: c.line
    Row {
        id: ph
        visible: p.label !== ""
        anchors { left: parent.left; top: parent.top; leftMargin: 18; topMargin: 15 }
        spacing: 9
        Text { id: pg; text: p.glyph; color: c.cyan; font.family: c.mono; font.pixelSize: 13 }
        Text { text: p.label; color: c.soft; font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 2.5
               anchors.verticalCenter: pg.verticalCenter }
        Rectangle {
            visible: p.count >= 0
            anchors.verticalCenter: pg.verticalCenter
            width: cnt.width + 12; height: 17; radius: 8.5
            color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.12)
            Text { id: cnt; anchors.centerIn: parent; text: p.count; color: c.cyan; font.family: c.mono; font.pixelSize: 11; font.bold: true }
        }
    }
    Rectangle {
        visible: p.action !== ""
        anchors { right: parent.right; rightMargin: 12; verticalCenter: ph.verticalCenter }
        width: Math.max(26, at.implicitWidth + 16); height: 26; radius: 13
        color: aMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.26) : aMa_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.15) : "transparent"
        border.width: 1; border.color: aMa_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35) : "transparent"
        scale: aMa.pressed ? 0.95 : 1
        Behavior on color { ColorAnimation { duration: 70 } }
        Behavior on border.color { ColorAnimation { duration: 70 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Text { id: at; anchors.centerIn: parent; text: p.action; color: c.cyan; font.family: c.mono; font.pixelSize: p.action.length > 2 ? 11 : 15 }
        HoverHandler { id: aMa_hh }
        MouseArea { id: aMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: p.actionClicked() }
        ToolTip.visible: p.actionTip !== "" && aMa_hh.hovered; ToolTip.delay: 500; ToolTip.text: p.actionTip
    }
    Rectangle { visible: ph.visible && !p.flat; anchors { left: parent.left; right: parent.right; top: ph.bottom; topMargin: 13 } height: 1; color: c.line }
    Item {
        id: body
        anchors { left: parent.left; right: parent.right; top: ph.visible ? ph.bottom : parent.top; bottom: parent.bottom
                  margins: 10; topMargin: ph.visible ? 19 : 10 }
    }
}
