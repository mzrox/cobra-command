// Switch 34×20; accent when on.
import QtQuick

Item {
    id: s
    property bool on: false
    signal toggled()
    width: 34; height: 20
    opacity: enabled ? 1 : 0.45
    Rectangle {
        anchors.fill: parent; radius: height / 2
        color: s.on ? (hh.hovered ? t.accentHi : t.accent) : (hh.hovered ? Qt.lighter(t.raised, 1.35) : Qt.lighter(t.raised, 1.2))
        Behavior on color { ColorAnimation { duration: t.med } }
        Rectangle {
            width: 14; height: 14; radius: 7; y: 3
            x: s.on ? parent.width - width - 3 : 3
            color: s.on ? t.onAccent : t.ink2
            Behavior on x { NumberAnimation { duration: t.med; easing.type: Easing.OutQuart } }
        }
    }
    Rectangle { anchors.fill: parent; anchors.margins: -3; radius: height; color: "transparent"; border.width: 2
                border.color: Qt.alpha(t.accent, .55); visible: s.activeFocus }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: s.toggled() }
    Keys.onSpacePressed: s.toggled()
}
