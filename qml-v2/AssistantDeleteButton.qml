// Icon button that asks twice: first click arms it (danger tint, "Click again"), second click within 3 s fires confirmed().
import QtQuick

UiIconButton {
    id: db
    property bool armed: false
    property string what: "Delete"
    signal confirmed()
    icon: "trash-2"
    danger: armed
    tip: armed ? "Click again to " + what.toLowerCase() : what
    color: armed ? Qt.alpha(t.danger, down ? .30 : .18) : down ? Qt.alpha(t.ink, .10) : hovered ? Qt.alpha(t.ink, .07) : "transparent"
    onClicked: { if (!armed) { armed = true; disarm.restart() } else { armed = false; disarm.stop(); confirmed() } }
    Timer { id: disarm; interval: 3000; onTriggered: db.armed = false }
}
