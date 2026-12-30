// Clients: the opened job, note or message, in the middle column. Everything saves itself; ← or Esc goes back.
// cid/type/iid are set once at creation and never change (ClientHome builds a new one per item).
import QtQuick
import QtQuick.Controls.Basic as C

Rectangle {
    id: op
    property var pg
    property string cid: ""
    property string type: ""
    property string iid: ""
    property bool gone: false                            // deleted here: don't save on the way out
    readonly property var it: { if (pg.d.id === cid) for (const x of pg.d[type + "s"] || []) if (x.id === iid) return x; return null }
    property string title0: ""
    property bool sealed: false
    radius: t.r3; color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
    Component.onCompleted: { title0 = it ? it.title : ""; sealed = !!it && !!it.sealed; ti.text = title0; ti.cursorPosition = 0
                             body.sourceComponent = type === "job" ? cJob : type === "note" ? cNote : cMsg }
    Component.onDestruction: {
        if (gone) return
        rename()
        if (body.item && body.item.leave) body.item.leave()
    }
    function rename() {
        const s = ti.text.trim()
        if (gone || sealed || s === "" || s === title0) return
        title0 = s
        if (type === "job") clients.updateJob(cid, iid, JSON.stringify({title: s}))
        else if (type === "note") clients.saveNote(cid, iid, s, body.item.value())
        else clients.saveMessage(cid, iid, s, body.item.value())
    }
    // a note/message you never named takes its first line as the name
    function autoTitle(text) {
        if (title0 !== "New note" && title0 !== "New message") return title0
        const l = text.split("\n").map(x => x.replace(/^[#>\-*\s]+/, "").trim()).filter(x => x && !/^(hi|hello|hey)\b.{0,24}$/i.test(x))[0] || ""
        if (l !== "") { title0 = l.slice(0, 60); if (!ti.activeFocus) { ti.text = title0; ti.cursorPosition = 0 } }
        return title0
    }

    Item {
        id: hd; x: 8; y: 8; width: parent.width - 16; height: 34
        TextInput {
            id: ti
            anchors { left: parent.left; leftMargin: 10; right: hr.left; rightMargin: 10; verticalCenter: parent.verticalCenter } clip: true
            color: t.ink; font.family: t.sans; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold; selectByMouse: true; readOnly: op.sealed
            selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
            onAccepted: focus = false
            onEditingFinished: { op.rename(); if (text.trim() === "") text = op.title0 }
            HoverHandler { cursorShape: Qt.IBeamCursor }
        }
        Row {
            id: hr; anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 4
            ClientStatus { visible: op.type === "job"; status: op.it && op.it.status ? op.it.status : "todo"; anchors.verticalCenter: parent.verticalCenter
                           onMenuRequested: (i) => op.pg.statusMenu(op.cid, op.iid, i) }
            UiButton { visible: op.type === "message"; text: "Copy"; icon: "copy"; size: "sm"; anchors.verticalCenter: parent.verticalCenter; onClicked: clients.copyText(body.item.value(), "message") }
            WorkConfirmIcon { label: "Delete " + op.type; box: 32
                              onConfirmed: {
                                  const i = op.iid, c = op.cid, k = op.type, page = op.pg
                                  op.gone = true; if (body.item.drop) body.item.drop()
                                  if (k === "job") clients.deleteJob(c, i); else if (k === "note") clients.deleteNote(c, i); else clients.deleteMessage(c, i)
                                  page.open = null
                              } }
        }
    }
    Loader { id: body; anchors { left: parent.left; right: parent.right; top: hd.bottom; topMargin: 8; bottom: parent.bottom; bottomMargin: 6 } }
    Component {
        id: cJob
        Flickable {
            id: jf
            contentHeight: je.height + 30; clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: UiScrollBar {}
            ClientJobEdit { id: je; pg: op.pg; row: op.it; x: 16; y: 4; width: jf.width - 32; Component.onCompleted: { cid = op.cid; jid = op.iid; load() } }
        }
    }
    Component {
        id: cNote
        Item {
            id: ne
            function value() { return ed.text }
            function drop() { ed.dirty = false }
            function leave() { if (op.sealed) return; ed.flush(); if (ed.text.trim() === "" && op.title0 === "New note") clients.deleteNote(op.cid, op.iid) }
            Component.onCompleted: { ed.setText(clients.note(op.cid, op.iid)); if (!op.sealed && ed.text === "") Qt.callLater(ed.focusEnd) }
            Text { visible: op.sealed && op.pg.secure; x: 18; text: "The original note, read only. It contains passwords."; color: t.ink3; font.pixelSize: t.fsSmall }
            UiEmpty { visible: op.sealed && !op.pg.secure; z: 2; anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 60 } icon: "lock-keyhole"; text: "This note contains passwords"; actionText: "Unlock"; onAction: op.pg.withPin(() => {}) }
            PlannerEditor {
                id: ed; anchors { fill: parent; topMargin: op.sealed ? 22 : 0; rightMargin: Math.max(0, parent.width - 780) } readOnly: op.sealed; measure: 2000; placeholder: op.sealed ? "" : "Write anything: ideas, code, links"
                onSave: (s) => { if (!op.gone && !op.sealed) clients.saveNote(op.cid, op.iid, op.autoTitle(s), s) }
                Connections { target: win; function onFlushRequested() { ed.flush() } }
                Connections { target: op.pg; function onSecureChanged() { if (op.sealed) ed.setText(clients.note(op.cid, op.iid)) } }
            }
        }
    }
    Component {
        id: cMsg
        Flickable {
            id: mf
            function value() { return mt.text }
            function drop() { mt.dirty = false }
            function leave() { mt.flush(); if (mt.text.trim() === "" && op.title0 === "New message") clients.deleteMessage(op.cid, op.iid) }
            contentHeight: mt.height + 24; clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: UiScrollBar {}
            Component.onCompleted: { mt.load(op.it ? op.it.text.trim() : ""); if (mt.text === "") Qt.callLater(() => mt.area.forceActiveFocus()) }
            ClientText { id: mt; x: 14; width: mf.width - 28; label: op.it && op.it.when ? op.it.when : ""; minH: 240; placeholder: "Write the message you'll send"
                         onSave: (s) => { if (!op.gone) clients.saveMessage(op.cid, op.iid, op.autoTitle(s), s) } }
        }
    }
}
