// Popover menu anchored to an item. items: [{text, icon, danger, action:"key"}] → triggered(key). open(anchorItem)
import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Effects

C.Popup {
    id: pm
    property var items: []
    signal triggered(string key)
    padding: 6
    width: 220
    modal: false
    focus: true
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
    function openAt(item) {
        const p = item.mapToItem(C.Overlay.overlay, 0, item.height + 6)
        x = Math.min(p.x, (C.Overlay.overlay ? C.Overlay.overlay.width : 9999) - width - 8)
        y = Math.max(8, Math.min(p.y, (C.Overlay.overlay ? C.Overlay.overlay.height : 9999) - implicitHeight - 8))     // never off the bottom
        parent = C.Overlay.overlay; open()
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: t.med; easing.type: Easing.OutQuart } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: t.fast } }
    background: Item {
        RectangularShadow { anchors.fill: bg; radius: bg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
        Rectangle { id: bg; anchors.fill: parent; radius: t.r3; color: t.overlay; border.width: 1; border.color: t.lineStrong }
    }
    contentItem: Column {
        spacing: 1
        Repeater {
            model: pm.items
            UiRow {
                required property var modelData
                width: pm.availableWidth; dense: true
                icon: modelData.icon || ""; title: modelData.text
                iconColor: modelData.danger ? t.danger : t.ink3
                onClicked: { pm.close(); pm.triggered(modelData.action) }
            }
        }
    }
}
