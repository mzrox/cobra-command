// Clients › Open jobs: every open job of every client, late first, then what was finished lately. List or board.
import QtQuick
import QtQuick.Controls.Basic as C
import "WorkSync.js" as WS

Item {
    id: al
    property var pg
    property string _raw: ""
    property var all: []
    readonly property string who: pg.whoFilter           // "*" everyone, "" me, or a name
    property var people: []                              // chips, only when someone else has an open job
    onWhoChanged: fill()
    readonly property bool board: pg.ui.board
    ListModel { id: am }
    function reload() {
        const j = clients.board(); if (j === _raw) return
        _raw = j; all = JSON.parse(j)
        const n = {}; for (const x of all) if (x.status !== "done") n[x.who] = (n[x.who] || 0) + 1
        const names = Object.keys(n).filter(k => k !== "").sort((a, b) => n[b] - n[a] || a.localeCompare(b))
        people = names.length === 0 ? [] : [["*", "Everyone"], ["", "Me" + (n[""] ? "  " + n[""] : "")]].concat(names.map(k => [k, k + "  " + n[k]]))
        if (who !== "*" && !people.some(p => p[0] === who)) pg.whoFilter = "*"
        fill()
    }
    function fill() {
        const rank = {late: 0, doing: 1, todo: 2, waiting: 3, done: 4}
        const r = all.filter(x => who === "*" || x.who === who).map((x, i) => Object.assign(x, {n: i, sec: x.dueTone < 0 ? "late" : x.status}))
        r.sort((a, b) => rank[a.sec] - rank[b.sec] || (a.sec === "done" ? a.n - b.n : (a.dueKey < b.dueKey ? -1 : a.dueKey > b.dueKey ? 1 : 0) || a.n - b.n))
        WS.sync(am, r, "id")
    }
    function focusBox() { box.focusInput() }
    Component.onCompleted: reload()
    Connections { target: clients; enabled: al.pg.active; function onChanged() { al.reload() } }
    Connections { target: al.pg; function onActiveChanged() { if (al.pg.active) al.reload() }
                  function onTick() { al.reload() } }
    readonly property var secName: ({late: "Late", doing: "Working on", todo: "To do", waiting: "Waiting on them", done: "Finished lately"})

    Item {
        id: hd; width: parent.width; height: 44
        UiIconButton { id: bk; icon: "arrow-left"; tip: "Back  Esc"; box: 34; iconSize: 18; x: -6; anchors.verticalCenter: parent.verticalCenter; onClicked: al.pg.back() }
        Column {
            x: 38; anchors.verticalCenter: parent.verticalCenter; spacing: 5
            Text { text: "Open jobs"; color: t.ink; font.pixelSize: 21; font.weight: Font.DemiBold; font.letterSpacing: -0.3 }
            Text { text: al.pg.m.open === 0 ? "Nothing open right now" : al.pg.m.open + (al.pg.m.open === 1 ? " open job" : " open jobs") + (al.pg.m.late > 0 ? "  ·  " + al.pg.m.late + " late" : "") + (al.pg.m.waiting > 0 ? "  ·  " + al.pg.m.waiting + " waiting on clients" : "")
                   color: t.ink3; font.pixelSize: t.fsSmall }
        }
        UiSegmented { anchors { right: parent.right; verticalCenter: parent.verticalCenter } model: [["list", "List", "list-checks"], ["board", "Board", "square-kanban"]]
                      current: al.board ? "board" : "list"; onPicked: (k) => al.pg.setUi({board: k === "board"}) }
    }
    UiInput {
        id: box
        readonly property var who: text.indexOf(":") > 0 ? JSON.parse(clients.whoFor(text)) : ({})
        anchors { top: hd.bottom; topMargin: 16 } width: parent.width; h: 42; icon: "plus"; clearable: false
        placeholder: "Add a job: client name, then the job, like “" + (lmName() || "acme").split(" ")[0].toLowerCase() + ": fix checkout fri 3pm @ali”"
        function lmName() { try { return JSON.parse(clients.list("", "client"))[0].name } catch (e) { return "" } }
        onAccepted: { if (who.id && who.text) { clients.addJob(who.id, who.text); text = "" } }
        input.rightPadding: wt.visible ? wt.width + 12 : 0
        Text { id: wt; visible: box.text !== ""; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
               text: box.who.id ? [box.who.text ? clients.jobBits(box.who.text) : "", "↵ adds to " + box.who.name].filter(x => x).join("  ·  ") : box.text.indexOf(":") > 0 ? "No client matches" : "Type a client name and a colon"; color: box.who.id ? t.accent : t.ink3; font.pixelSize: t.fsSmall }
    }
    Flickable {
        id: pf; visible: al.people.length > 0
        anchors { top: box.bottom; topMargin: visible ? 12 : 0 } width: parent.width; height: visible ? 34 : 0; contentWidth: ps.width; clip: true; boundsBehavior: Flickable.StopAtBounds; flickableDirection: Flickable.HorizontalFlick
        UiSegmented { id: ps; model: al.people; current: al.who; onPicked: (k) => al.pg.whoFilter = k }
    }
    ListView {
        id: av
        visible: !al.board
        anchors { top: pf.bottom; topMargin: 4; left: parent.left; right: parent.right; bottom: parent.bottom }
        model: am; clip: true; spacing: 1; boundsBehavior: Flickable.StopAtBounds; bottomMargin: 20
        C.ScrollBar.vertical: UiScrollBar {}
        section.property: "sec"
        section.delegate: Item {
            required property string section
            width: av.width; height: 40
            Text { x: 12; anchors { bottom: parent.bottom; bottomMargin: 8 } text: al.secName[parent.section] || ""; color: parent.section === "late" ? t.danger : t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
        }
        delegate: ClientJobRow { required property var model; width: av.width; pg: al.pg; job: model; showClient: true; onClicked: al.pg.reveal(model.cid, "job", model.id) }
    }
    UiEmpty { visible: !al.board && am.count === 0; anchors { horizontalCenter: parent.horizontalCenter; top: box.bottom; topMargin: 70 } icon: "circle-check"; text: "No jobs yet"
              hint: "Add one above, or pick a client on the left." }
    Loader {
        anchors { top: pf.bottom; topMargin: 16; left: parent.left; right: parent.right; bottom: parent.bottom }
        active: al.board
        sourceComponent: ClientBoard { active: al.pg.active; who: al.who; onOpenJob: (c, j) => al.pg.reveal(c, "job", j) }
    }
}
