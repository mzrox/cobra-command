// Two-click destructive icon button (Work/Clipboard): first click arms (danger fill + check glyph, 3 s), second fires.
import QtQuick

UiIconButton {
    id: ci
    property bool armed: false
    property string armedTip: "Click again to confirm"
    property string label: "Delete"
    signal confirmed()
    danger: true
    icon: armed ? "check" : "trash-2"
    tint: armed ? t.onAccent : hovered ? t.danger : t.ink3
    color: armed ? t.danger : down ? Qt.alpha(t.danger, .26) : hovered ? Qt.alpha(t.danger, .14) : "transparent"
    tip: armed ? armedTip : label
    onClicked: { if (!armed) { armed = true; dis.restart() } else { armed = false; dis.stop(); confirmed() } }
    Timer { id: dis; interval: 3000; onTriggered: ci.armed = false }
}
