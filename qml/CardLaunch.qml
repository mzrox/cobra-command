// Home card: frequently launched apps.
import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    label: "LAUNCH"; glyph: home.g(0xF0544)
    Grid {
        id: lg
        anchors.fill: parent
        columns: 4; rowSpacing: 4; columnSpacing: 4
        readonly property real cw: (width - columnSpacing * 3) / 4
        Repeater {
            model: home.freq
            Rectangle {
                required property var modelData
                width: lg.cw; height: 76; radius: 12
                color: lma.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.10) : lma_hh.hovered ? c.raised : "transparent"
                border.width: 1; border.color: lma_hh.hovered ? c.line : "transparent"
                scale: lma.pressed ? 0.95 : 1
                Behavior on color { ColorAnimation { duration: 70 } }
                Behavior on border.color { ColorAnimation { duration: 70 } }
                Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                AppIcon { id: li; anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 10 } size: 32; name: parent.modelData.icon }
                Text { anchors { top: li.bottom; topMargin: 8; left: parent.left; right: parent.right; leftMargin: 4; rightMargin: 4 }
                       horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                       text: parent.modelData.title; color: lma_hh.hovered ? c.ice : c.soft; font.family: c.sans; font.pixelSize: 11
                       Behavior on color { ColorAnimation { duration: 70 } } }
                HoverHandler { id: lma_hh }
                MouseArea { id: lma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { search.run(JSON.stringify(parent.modelData), false); win.hideWin() } }
            }
        }
    }
}
