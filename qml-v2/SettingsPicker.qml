// Model picker: a quiet trigger showing the current model; opens an overlay list of installed Ollama models.
import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Effects

Rectangle {
    id: pk
    property string value: ""
    property var models: []                                // [{name, size}]
    property bool allowSame: false
    property string sameLabel: "Same as smart model"
    property bool pageActive: true
    signal chose(string name)
    function pretty(n) { return n === "" ? sameLabel : n.startsWith("claude:") ? "Claude " + n.charAt(7).toUpperCase() + n.slice(8) + " · cloud" : n.replace(":latest", "").replace("huihui_ai/", "").replace("-abliterated", " uncensored") }
    onPageActiveChanged: if (!pageActive) pop.close()

    implicitWidth: 240; implicitHeight: 32
    radius: t.r2
    color: ma.pressed ? Qt.lighter(t.raised, 1.25) : hh.hovered || pop.opened ? Qt.lighter(t.raised, 1.14) : t.raised
    Behavior on color { ColorAnimation { duration: t.fast } }
    Rectangle { anchors.fill: parent; anchors.margins: -3; radius: parent.radius + 3; color: "transparent"
                border.width: 2; border.color: Qt.alpha(t.accent, .55); visible: pk.activeFocus }
    Text { id: lab; anchors { left: parent.left; leftMargin: 12; right: chev.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
           text: pk.pretty(pk.value); color: t.ink; elide: Text.ElideRight; font.pixelSize: t.fsBody; font.weight: Font.Medium }
    UiIcon { id: chev; name: "chevrons-up-down"; size: 14; color: t.ink3; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    MouseArea { id: ma; anchors.fill: parent; onClicked: pk.openPop() }
    Keys.onPressed: (e) => { if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { pk.openPop(); e.accepted = true } }
    activeFocusOnTab: true

    function openPop() {
        const p = pk.mapToItem(C.Overlay.overlay, pk.width - pop.width, pk.height + 6)
        pop.x = Math.max(8, p.x); pop.y = p.y
        pop.parent = C.Overlay.overlay; pop.open()
    }

    C.Popup {
        id: pop
        width: 300; padding: 6
        modal: false; focus: true
        closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: t.med; easing.type: Easing.OutQuart } }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: t.fast } }
        background: Item {
            RectangularShadow { anchors.fill: bg; radius: bg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
            Rectangle { id: bg; anchors.fill: parent; radius: t.r3; color: t.overlay; border.width: 1; border.color: t.lineStrong }
        }
        contentItem: Column {
            spacing: 1
            Text { visible: pk.models.length === 0; width: pop.availableWidth; padding: 10; wrapMode: Text.Wrap
                   text: "No models found — is Ollama running?"; color: t.ink3; font.pixelSize: t.fsSmall }
            Repeater {
                model: (pk.allowSame ? [{name: "", size: ""}] : []).concat(pk.models)
                UiRow {
                    required property var modelData
                    width: pop.availableWidth; dense: true
                    title: pk.pretty(modelData.name); meta: modelData.size || ""
                    selected: modelData.name === pk.value
                    onClicked: { pop.close(); pk.chose(modelData.name) }
                }
            }
        }
    }
}
