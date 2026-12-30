// Thin scrollbar: 6 px thumb, visible while hovered/scrolling.
import QtQuick
import QtQuick.Controls.Basic as C

C.ScrollBar {
    id: sb
    width: 10
    padding: 2
    policy: C.ScrollBar.AsNeeded
    contentItem: Rectangle {
        implicitWidth: 6; radius: 3
        color: sb.pressed ? Qt.alpha(t.ink, .40) : sb.hovered ? Qt.alpha(t.ink, .28) : Qt.alpha(t.ink, .16)
        opacity: sb.active || sb.hovered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: t.med } }
    }
    background: null
}
