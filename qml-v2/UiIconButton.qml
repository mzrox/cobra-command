// Square ghost icon button with tooltip
import QtQuick

Rectangle {
    id: ib
    property string icon: "circle"
    property string tip: ""
    property int box: 30
    property int iconSize: 16
    property bool active: false                           // toggled/selected look
    property bool danger: false
    property color tint: danger ? t.danger : active ? t.accent : (hovered ? t.ink : t.ink2)
    readonly property bool hovered: hh.hovered && enabled
    readonly property bool down: ma.pressed && enabled
    signal clicked()
    width: box; height: box; radius: t.r2
    color: active ? Qt.alpha(t.accent, down ? .26 : .16) : down ? Qt.alpha(t.ink, .10) : hovered ? Qt.alpha(t.ink, .07) : "transparent"
    opacity: enabled ? 1 : 0.4
    scale: down ? 0.94 : 1
    Behavior on color { ColorAnimation { duration: t.fast } }
    Behavior on scale { NumberAnimation { duration: t.fast; easing.type: Easing.OutQuart } }
    UiIcon { anchors.centerIn: parent; name: ib.icon; size: ib.iconSize; color: ib.tint }
    Rectangle { anchors.fill: parent; anchors.margins: -2; radius: parent.radius + 2; color: "transparent"; border.width: 2
                border.color: Qt.alpha(t.accent, .55); visible: ib.activeFocus }
    HoverHandler { id: hh; cursorShape: ib.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    MouseArea { id: ma; anchors.fill: parent; enabled: ib.enabled; acceptedButtons: Qt.LeftButton; onClicked: ib.clicked() }
    UiTooltip { target: ib; text: ib.tip; shown: ib.hovered && ib.tip !== "" }
}
