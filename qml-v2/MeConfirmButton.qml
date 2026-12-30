// Icon button that needs a second click within 3 s (destructive actions). Armed = danger fill + "click again" tooltip.
import QtQuick

Rectangle {
    id: cb
    property string icon: "trash-2"
    property string tip: ""
    property string armedTip: "Click again to delete"
    property int box: 28
    property int iconSize: 15
    property bool armed: false
    readonly property bool hovered: hh.hovered && enabled
    signal confirmed()
    width: box; height: box; radius: t.r2
    color: armed ? (ma.pressed ? Qt.alpha(t.danger, .5) : Qt.alpha(t.danger, .32)) : ma.pressed ? Qt.alpha(t.danger, .2) : hovered ? Qt.alpha(t.danger, .12) : "transparent"
    opacity: enabled ? 1 : 0.4
    scale: ma.pressed ? 0.94 : 1
    Behavior on color { ColorAnimation { duration: t.fast } }
    Behavior on scale { NumberAnimation { duration: t.fast; easing.type: Easing.OutQuart } }
    UiIcon { anchors.centerIn: parent; name: cb.icon; size: cb.iconSize; color: cb.armed || cb.hovered ? t.danger : t.ink2 }
    Rectangle { anchors.fill: parent; anchors.margins: -2; radius: parent.radius + 2; color: "transparent"; border.width: 2
                border.color: Qt.alpha(t.accent, .55); visible: cb.activeFocus }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    MouseArea {
        id: ma; anchors.fill: parent
        onClicked: { if (!cb.armed) { cb.armed = true; disarm.restart(); return } cb.armed = false; cb.confirmed() }
    }
    Timer { id: disarm; interval: 3000; onTriggered: cb.armed = false }
    UiTooltip { target: cb; text: cb.armed ? cb.armedTip : cb.tip; shown: cb.hovered || cb.armed }
}
