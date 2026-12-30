// Home card: recent files.
import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    label: "RECENT FILES"; glyph: home.g(0xF0214)
    ListView {
        id: recentList
        anchors.fill: parent
        clip: true; spacing: 2
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        model: home.recent
        ScrollBar.vertical: ThinBar {}
        delegate: Rectangle {
            required property var modelData
            width: recentList.width - (recentList.ScrollBar.vertical.visible ? 12 : 0); height: 40; radius: 9
            color: fma.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.10) : fma_hh.hovered ? c.raised : "transparent"
            Behavior on color { ColorAnimation { duration: 70 } }
            ToolTip.visible: fma_hh.hovered; ToolTip.delay: 900; ToolTip.text: "click: open  ·  right-click: show in folder"
            AppIcon { id: fi; anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter } size: 22; name: "mime:" + parent.modelData.path }
            Column {
                anchors { left: fi.right; leftMargin: 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                Text { width: parent.width; text: parent.parent.modelData.name; color: c.soft; elide: Text.ElideMiddle; font.family: c.sans; font.pixelSize: 12 }
                Text { width: parent.width; text: parent.parent.modelData.dir; color: c.faint; elide: Text.ElideMiddle; font.family: c.mono; font.pixelSize: 10 }
            }
            HoverHandler { id: fma_hh }
            MouseArea { id: fma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (m) => { if (m.button === Qt.RightButton) sys.reveal(parent.modelData.path); else sys.open(parent.modelData.path); win.hideWin() } }
        }
        Empty { visible: home.recent.length === 0; text: "no recent files" }
    }
}
