// One card on the customisable Home. Home.relayout() sets x/y/size; this adds the edit chrome
// (drag handle, ← ↑ ↓ → moves, height − ⇕ +, hide ✕) and the morning highlight border.
import QtQuick
import QtQuick.Controls.Basic

Item {
    id: slot
    required property string cid
    property Item home
    property string title: ""
    property bool glow: false
    default property alias content: holder.data
    readonly property bool editing: !!home && home.editing
    readonly property bool dragging: dh.active
    readonly property bool animate: editing && !dragging && home.dragged !== slot
    visible: false
    z: dragging ? 50 : 0

    Behavior on x { enabled: slot.animate; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: slot.animate; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on width { enabled: slot.animate; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on height { enabled: slot.animate; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    Item {
        id: holder
        anchors.fill: parent
        clip: true                                      // a squeezed card never spills over its neighbours
        opacity: slot.editing ? 0.32 : 1
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }

    // morning highlight: a soft accent ring that fades out
    Rectangle {
        anchors.fill: parent; anchors.margins: -3; radius: 17
        color: "transparent"; border.width: 3
        border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.14)
        opacity: slot.glow ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
    }
    Rectangle {
        anchors.fill: parent; radius: 14
        color: "transparent"; border.width: 1.5
        border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.75)
        opacity: slot.glow ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
    }

    component EBtn: Rectangle {
        id: eb
        property string t
        property string tip: ""
        property bool warn: false
        property bool on: true
        signal clicked()
        width: 22; height: 22; radius: 6
        opacity: on ? 1 : 0.3
        color: ema.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.26) : ema_hh.hovered ? (eb.warn ? Qt.rgba(1, 0.3, 0.43, 0.14) : Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.14)) : "transparent"
        scale: ema.pressed ? 0.95 : 1
        Behavior on color { ColorAnimation { duration: 70 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Text { anchors.centerIn: parent; text: eb.t; color: ema_hh.hovered ? (eb.warn ? c.red : c.cyan) : c.soft
               font.family: c.mono; font.pixelSize: 13
               Behavior on color { ColorAnimation { duration: 70 } } }
        HoverHandler { id: ema_hh }
        MouseArea { id: ema; anchors.fill: parent; hoverEnabled: true; enabled: eb.on; cursorShape: Qt.PointingHandCursor; onClicked: eb.clicked() }
        ToolTip.visible: ema_hh.hovered && eb.tip !== ""; ToolTip.delay: 500; ToolTip.text: eb.tip
    }

    // ── edit mode ──
    Rectangle {
        anchors.fill: parent; radius: 14
        visible: slot.editing
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], slot.dragging ? 0.8 : 0.28)
        Behavior on border.color { ColorAnimation { duration: 70 } }
        MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons }   // the card is inert while editing

        Rectangle {
            id: ebar
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7 }
            height: 32; radius: 9
            color: slot.dragging ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.16) : c.raised
            border.width: 1; border.color: slot.dragging ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
            Behavior on color { ColorAnimation { duration: 70 } }

            Item {                                          // drag area: handle + title
                id: grip
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: btns.left; rightMargin: 4 }
                Text { id: hdl; anchors { left: parent.left; leftMargin: 9; verticalCenter: parent.verticalCenter }
                       text: "⠿"; color: gh.hovered || slot.dragging ? c.cyan : c.muted; font.family: c.mono; font.pixelSize: 15 }
                Text { anchors { left: hdl.right; leftMargin: 8; right: parent.right; verticalCenter: parent.verticalCenter }
                       text: slot.title; elide: Text.ElideRight; color: c.ice; font.family: c.sans; font.pixelSize: 12; font.weight: Font.DemiBold }
                HoverHandler { id: gh; cursorShape: slot.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
                DragHandler {
                    id: dh
                    target: slot
                    grabPermissions: PointerHandler.CanTakeOverFromAnything
                    onActiveChanged: if (active) slot.home.dragStart(slot); else slot.home.dragEnd(slot)
                    onTranslationChanged: if (active) slot.home.dragMove(slot)
                }
            }
            Row {
                id: btns
                anchors { right: parent.right; rightMargin: 5; verticalCenter: parent.verticalCenter }
                spacing: 1
                readonly property var pos: slot.home && slot.editing ? slot.home.posOf(slot.cid, slot.home.lay) : [0, 0, 1]
                EBtn { t: "←"; tip: "move to the left column"; on: btns.pos[0] > 0; onClicked: slot.home.move(slot.cid, -1, 0) }
                EBtn { t: "↑"; tip: "move up"; on: btns.pos[1] > 0; onClicked: slot.home.move(slot.cid, 0, -1) }
                EBtn { t: "↓"; tip: "move down"; on: btns.pos[1] < btns.pos[2] - 1; onClicked: slot.home.move(slot.cid, 0, 1) }
                EBtn { t: "→"; tip: "move to the right column"; on: btns.pos[0] < 2; onClicked: slot.home.move(slot.cid, 1, 0) }
                Item { width: 6; height: 1 }
                EBtn { t: "−"; tip: "shorter"; onClicked: slot.home.resize(slot.cid, -20) }
                EBtn { t: "⇕"; tip: slot.home && slot.editing && slot.home.isFill(slot.cid, slot.home.lay) ? "fixed height" : "fill the column"
                       on: true; warn: false
                       Rectangle { anchors.fill: parent; radius: 6; color: "transparent"; border.width: 1
                                   border.color: slot.home && slot.editing && slot.home.isFill(slot.cid, slot.home.lay) ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : "transparent" }
                       onClicked: slot.home.toggleFill(slot.cid) }
                EBtn { t: "+"; tip: "taller"; onClicked: slot.home.resize(slot.cid, 20) }
                Item { width: 6; height: 1 }
                EBtn { t: "✕"; tip: "hide this card"; warn: true; onClicked: slot.home.hideCard(slot.cid) }
            }
        }
    }
}
