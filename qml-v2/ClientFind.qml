// Clients › search results: the login, job, note, message or file itself, ready to use. ↑↓ moves, ↵ opens.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: fi
    property var pg
    property string query: ""
    property var rows: []
    readonly property var icons: ({client: "user-round", login: "key-round", job: "list-checks", note: "notebook-text", message: "message-square", file: "paperclip"})
    readonly property var names: ({client: fi.pg.mine ? "Mine" : "Client", login: "Login", job: "Job", note: "Note", message: "Message", file: "File"})
    function reset() { rows = JSON.parse(clients.find(query, pg.scope)); fv.currentIndex = 0 }
    function move(k) { fv.currentIndex = Math.max(0, Math.min(rows.length - 1, fv.currentIndex + k)) }
    function run() { const r = rows[fv.currentIndex]; if (r) use(r) }
    function use(r) { if (r.type === "login" && r.url) clients.openLogin(r.cid, r.id); else pg.reveal(r.cid, r.type, r.id) }
    Component.onCompleted: reset()
    Connections { target: clients; function onChanged() { const i = fv.currentIndex; fi.rows = JSON.parse(clients.find(fi.query, fi.pg.scope)); fv.currentIndex = Math.min(i, fi.rows.length - 1) } }

    Text { id: hd; y: 10; text: fi.rows.length ? fi.rows.length + (fi.rows.length === 1 ? " result" : " results") + (fi.rows.length === 60 ? " or more" : "") : ""; color: t.ink3; font.pixelSize: t.fsSmall }
    Text { anchors { right: parent.right; baseline: hd.baseline } visible: fi.rows.length > 0; text: "↑↓ move   ↵ open   Esc back"; color: t.ink3; font.pixelSize: t.fsSmall }
    ListView {
        id: fv
        anchors { fill: parent; topMargin: 36 } bottomMargin: 20
        model: fi.rows; clip: true; spacing: 1; boundsBehavior: Flickable.StopAtBounds; highlightMoveDuration: 0
        C.ScrollBar.vertical: UiScrollBar {}
        delegate: Rectangle {
            id: r
            required property var modelData
            required property int index
            readonly property bool cur: fv.currentIndex === index
            width: fv.width; height: 52; radius: t.r2
            color: cur ? Qt.alpha(t.accent, .11) : rh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
            HoverHandler { id: rh; cursorShape: Qt.PointingHandCursor }
            MouseArea { anchors.fill: parent; onClicked: fi.use(r.modelData) }
            UiIcon { id: ic; x: 14; name: fi.icons[r.modelData.type]; size: 16; color: r.cur ? t.accent : t.ink3; anchors.verticalCenter: parent.verticalCenter }
            Column {
                anchors { left: ic.right; leftMargin: 14; right: ac.left; rightMargin: 12; verticalCenter: parent.verticalCenter } spacing: 3
                Text { width: parent.width; text: r.modelData.title; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium; elide: Text.ElideRight; textFormat: Text.PlainText }
                Text { width: parent.width; text: [fi.names[r.modelData.type], r.modelData.type === "client" ? "" : r.modelData.client, r.modelData.sub].filter(x => x).join("  ·  ")
                       color: t.ink3; font.pixelSize: t.fsSmall; elide: Text.ElideRight; textFormat: Text.PlainText }
            }
            Row {
                id: ac; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } spacing: 4
                Text { visible: text !== ""; text: r.modelData.dueLabel; color: r.modelData.dueTone < 0 ? t.danger : r.modelData.dueTone > 0 ? t.warning : t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter; rightPadding: 8 }
                ClientStatus { visible: r.modelData.type === "job"; status: r.modelData.status || "todo"; interactive: r.modelData.type === "job"; anchors.verticalCenter: parent.verticalCenter
                               onMenuRequested: (it) => fi.pg.statusMenu(r.modelData.cid, r.modelData.id, it) }
                UiButton { visible: r.modelData.type === "login" && r.modelData.url !== ""; text: "Open"; icon: "arrow-up-right"; size: "sm"; onClicked: clients.openLogin(r.modelData.cid, r.modelData.id) }
                UiButton { visible: r.modelData.has; text: "Password"; icon: "copy"; size: "sm"; onClicked: { const c = r.modelData.cid, i = r.modelData.id; fi.pg.withPin(() => clients.copySecret(c, i)) } }
                UiButton { visible: r.modelData.type === "login"; text: "Show"; size: "sm"; variant: "ghost"; onClicked: fi.pg.reveal(r.modelData.cid, "login", r.modelData.id) }
            }
        }
    }
    UiEmpty { visible: fi.rows.length === 0; anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 110 } icon: "search"; text: "Nothing matches “" + fi.query + "”"
              hint: "Search looks at names, logins, jobs, notes, messages and file names." }
}
