// Small popover next to the thing you clicked (same look as UiMenu), for anything that is not a plain menu. Esc or a click outside closes it.
import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Effects

C.Popup {
    id: po
    padding: 12
    modal: false
    focus: true
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
    function openAt(item) {
        const o = C.Overlay.overlay, p = item.mapToItem(o, 0, item.height + 6)
        parent = o; x = Math.max(8, Math.min(p.x, o.width - width - 8))
        y = Qt.binding(() => Math.max(8, Math.min(p.y, o.height - implicitHeight - 8)))
        open()
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: t.med; easing.type: Easing.OutQuart } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: t.fast } }
    background: Item {
        RectangularShadow { anchors.fill: bg; radius: bg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
        Rectangle { id: bg; anchors.fill: parent; radius: t.r3; color: t.overlay; border.width: 1; border.color: t.lineStrong }
    }
}
