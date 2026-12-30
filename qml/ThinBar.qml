// Slim scrollbar: a 12 px grab zone, the handle widens and brightens on hover/drag.
import QtQuick
import QtQuick.Controls.Basic

ScrollBar {
    id: sb
    readonly property bool hot: hovered || pressed
    width: 12
    visible: size < 1
    minimumSize: 0.08
    leftPadding: hot ? 4 : 7; rightPadding: 1; topPadding: 2; bottomPadding: 2
    Behavior on leftPadding { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    contentItem: Rectangle {
        implicitWidth: 4
        radius: width / 2
        color: sb.pressed ? c.cyan : sb.hovered ? c.muted : c.faint
        opacity: sb.hot ? 1 : sb.active ? 0.9 : 0.45
        Behavior on color { ColorAnimation { duration: 80 } }
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }
    background: Item {}
}
