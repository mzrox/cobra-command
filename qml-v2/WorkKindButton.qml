// Kind picker button for workspace items: icon + label + chevron; opens a menu (handled by the caller).
import QtQuick

Rectangle {
    id: kb
    property string kind: "app"
    property string label: ""
    property string icon: "app-window"
    readonly property bool hovered: hh.hovered
    signal clicked()
    width: 118; height: 34; radius: t.r3
    color: ma.pressed ? Qt.lighter(t.raised, 1.25) : hovered ? Qt.lighter(t.raised, 1.14) : t.raised
    Behavior on color { ColorAnimation { duration: t.fast } }
    UiIcon { id: ic; name: kb.icon; size: 15; color: t.ink2; anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter } }
    Text { anchors { left: ic.right; leftMargin: 8; right: cv.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
           text: kb.label; color: t.ink; font.pixelSize: t.fsBody; elide: Text.ElideRight }
    UiIcon { id: cv; name: "chevron-down"; size: 14; color: t.ink3; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    MouseArea { id: ma; anchors.fill: parent; onClicked: kb.clicked() }
    UiTooltip { target: kb; shown: kb.hovered; text: "Change what this opens" }
}
