// Clients block: notes or messages as plain lines. Click opens in the middle.
import QtQuick

Column {
    id: rw
    property var pg
    property var rows
    property string type: "note"
    property bool all: false
    readonly property int cap: 5
    width: parent ? parent.width : 0
    Repeater {
        model: rw.rows
        Rectangle {
            id: r
            required property var model
            required property int index
            readonly property bool cur: !!rw.pg.open && rw.pg.open.id === model.id
            visible: rw.all || index < rw.cap || cur
            width: rw.width; height: 36; radius: t.r2
            color: cur ? Qt.alpha(t.accent, .13) : rh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
            HoverHandler { id: rh; cursorShape: Qt.PointingHandCursor }
            MouseArea { anchors.fill: parent; onClicked: rw.pg.openItem(rw.type, r.model.id) }
            Text { anchors { left: parent.left; leftMargin: 10; right: rt.left; rightMargin: 8; verticalCenter: parent.verticalCenter } text: r.model.title; color: t.ink; font.pixelSize: t.fsBody; elide: Text.ElideRight; textFormat: Text.PlainText }
            Row {
                id: rt; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter } spacing: 6
                UiIcon { visible: !!r.model.sealed; name: "lock-keyhole"; size: 12; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                Text { visible: rw.type === "message" && rw.width > 380; text: r.model.when || ""; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                UiIconButton { visible: rw.type === "message"; box: 28; iconSize: 14; icon: "copy"; tip: "Copy message"; onClicked: clients.copyText(r.model.text, "message") }
            }
        }
    }
    Text { visible: rw.rows.count === 0; x: 10; height: 38; verticalAlignment: Text.AlignVCenter; color: t.ink3; font.pixelSize: t.fsSmall; width: parent.width - 20; elide: Text.ElideRight
           text: rw.type === "note" ? "Ideas, code, links" : "What you send back to them is kept here" }
    UiButton { visible: rw.rows.count > rw.cap; text: rw.all ? "Show fewer" : "Show all " + rw.rows.count; size: "sm"; variant: "ghost"; onClicked: rw.all = !rw.all }
}
