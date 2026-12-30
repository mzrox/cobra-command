// Clients (scope "client") and Me › Accounts & projects (scope "mine"): cards first; a client opens as its own page (ClientHome), a job or note inside that.
// One way back everywhere: ← or Esc, one step at a time (job → client → list). Open jobs of everyone (ClientAll) is a page too. Backend: clients.py (`clients`).
// Passwords never sit in these models: they are fetched one at a time on reveal.
import QtQuick
import QtQuick.Controls.Basic as C
import "WorkSync.js" as WS

Item {
    id: cp
    property bool active: false
    property string scope: "client"
    readonly property bool mine: scope === "mine"
    property int pad: 36
    property string selId: ""                            // "" = the list
    property string whoFilter: "*"                       // open jobs of: "*" everyone, "" me, or a name
    signal tick()                                        // once a minute while this page is on screen: "in 5 min" becomes "late"
    Timer { interval: 60000; repeat: true; running: cp.active; onTriggered: { cp.reload(); cp.tick() } }
    property bool jobsView: false                        // the open-jobs page instead of the list
    property bool _keep: false                           // opened by the launcher: pressing the sidebar must not reset it
    property int hl: -1                                  // keyboard highlight in the list
    property var open: null                              // {type: job|note|message, id}
    property string openLogin: ""
    property var m: ({loaded: false, error: "", total: 0, open: 0, late: 0})
    property var d: ({})
    property var ex: ({})
    property var ui: ({main: ["jobs", "messages"], side: ["logins", "notes", "files"], closed: [], board: false})
    property bool _uiRead: false
    property bool showArchived: false
    property int nArchived: 0
    property string groups: ""                           // which card groups exist, in order
    onShowArchivedChanged: { _raw = ""; reload() }
    property string _raw: ""
    property string _draw: ""
    property bool secure: true
    readonly property bool searching: filt.text.trim() !== ""
    property alias jobsM: jm
    property alias loginsM: gm
    property alias messagesM: mm
    property alias filesM: fm
    property alias notesM: nm
    ListModel { id: lm }
    ListModel { id: jm }
    ListModel { id: gm }
    ListModel { id: mm }
    ListModel { id: fm }
    ListModel { id: nm }

    function setUi(o) { ui = Object.assign({}, ui, o); clients.setUi(JSON.stringify(o), scope) }
    function reload() {
        m = JSON.parse(clients.meta(scope)); secure = m.secure
        if (m.loaded && !_uiRead) { _uiRead = true; ui = JSON.parse(clients.ui(scope)) }
        const j = clients.list(filt.text, scope)
        if (j !== _raw) {
            _raw = j
            const q = filt.text.trim() !== ""            // not `searching`: that binding can lag behind the text here
            const all = JSON.parse(j); nArchived = all.filter(r => r.group === "archived").length
            const r = all.filter(r => r.group !== "archived" || showArchived || q)
            groups = r.map(x => x.group).filter((g, i, l) => l.indexOf(g) === i).join(",")
            if (lvHover.hovered && !q) WS.patch(lm, r, "id"); else WS.sync(lm, r, "id")
        }
        if (selId !== "" && m.loaded && clients.scopeOf(selId) !== scope) show("")
        else refreshDetail()
    }
    function refreshDetail() {
        const j = selId ? clients.get(selId) : "{}"
        if (j === _draw) return
        _draw = j
        const n = JSON.parse(j)
        WS.sync(jm, n.jobs || [], "id"); WS.sync(gm, n.logins || [], "id"); WS.sync(mm, n.messages || [], "id")
        WS.sync(fm, n.files || [], "id"); WS.sync(nm, n.notes || [], "id")
        d = n
        if (open && !(n[open.type + "s"] || []).some(x => x.id === open.id)) open = null
    }
    function show(id) {
        if (id === selId) { open = null; return }
        open = null; openLogin = ""
        selId = id; refreshDetail()
        ex = id ? JSON.parse(clients.extras(id)) : {}
    }
    function openItem(type, id) { open = {type: type, id: id} }
    function home() { filt.text = ""; jobsView = false; whoFilter = "*"; hl = -1; show("") }
    // any item from anywhere: go to its client and open it there
    function reveal(cid, type, id) {
        filt.text = ""; reload(); if (selId !== cid) show(cid)
        if (type === "login") openLogin = id
        else if (type === "file") clients.openFile(cid, id)
        else if (type !== "client") openItem(type, id)
    }
    function back() {
        if (dialogOpen) { edDlg.open = lgDlg.open = addDlg.open = delDlg.open = pinDlg.open = false; return true }
        if (searching) { filt.text = ""; return true }
        if (open) { open = null; return true }
        if (selId !== "") { show(""); if (!jobsView) Qt.callLater(filt.focusInput); return true }       // back to where you came from: the list or open jobs
        if (jobsView) { jobsView = false; Qt.callLater(filt.focusInput); return true }
        return false
    }
    function indexOf(id) { for (let i = 0; i < lm.count; i++) if (lm.get(i).id === id) return i; return -1 }
    function step(k) {                                   // Ctrl+↑↓ : previous / next client
        const i = indexOf(selId) + k
        if (selId !== "" && i >= 0 && i < lm.count) show(lm.get(i).id)
    }
    function takePending() { const p = clients.takePending(scope); if (p === "") return; _keep = true; filt.text = ""; reload(); if (p === "board") { show(""); jobsView = true } else { show(p); const it = JSON.parse(clients.takePendingItem()); if (it.type) reveal(p, it.type, it.id) } }
    function startAdd() { addKind = mine ? "project" : "client"; addName.text = ""; addDlg.open = true; Qt.callLater(() => addName.focusInput()) }
    function focusFilter() { jobsView = false; show(""); filt.focusInput() }
    function focusBox(kind) { if (homeL.item) homeL.item.focusBox(kind) }
    function newNote() { const id = clients.saveNote(selId, "", "", ""); refreshDetail(); openItem("note", id) }
    function newMessage() { const id = clients.saveMessage(selId, "", "New message", " "); refreshDetail(); openItem("message", id) }
    function editLogin(l) { lgDlg.start(l) }
    function editDetails() { edDlg.start() }
    function dropPanel(key, col, idx) {
        const o = {main: ui.main.filter(k => k !== key), side: ui.side.filter(k => k !== key)}
        o[col].splice(Math.max(0, Math.min(o[col].length, idx)), 0, key); setUi(o)
    }
    function toggleClosed(key) { setUi({closed: ui.closed.indexOf(key) >= 0 ? ui.closed.filter(k => k !== key) : ui.closed.concat([key])}) }
    property string addKind: "client"
    readonly property bool dialogOpen: edDlg.open || lgDlg.open || addDlg.open || delDlg.open || pinDlg.open

    onActiveChanged: {
        if (active) { clients.activate(); reload(); takePending(); if (selId) ex = JSON.parse(clients.extras(selId)); win.backPage = cp }
    }
    Component.onCompleted: {
        reload(); takePending()
        if (!mine) for (const a of Qt.application.arguments) if (a.startsWith("--cl=")) Qt.callLater(() => cp.dev(a.slice(5)))      // dev renders only
    }
    function dev(k) {
        if (k === "board") { jobsView = true; ui = Object.assign({}, ui, {board: true}); return }
        if (k === "jobs") { jobsView = true; return }
        if (k.startsWith("find:")) { filt.text = k.slice(5); return }
        show(lm.get(0).id)
        if (k === "job") openItem("job", jm.get(0).id); else if (k === "note") openItem("note", nm.get(0).id)
        else if (k === "message") openItem("message", mm.get(0).id); else if (k === "login") openLogin = gm.get(0).id
        else if (k.startsWith("box:")) Qt.callLater(() => homeL.item.setBox(k.slice(4).replace(/\\n/g, "\n")))
        else if (k === "edit") edDlg.start()
    }
    Connections {
        target: clients
        function onChanged() { if (cp.active || !cp.m.loaded) cp.reload() }
        function onAdded(id) { if (clients.scopeOf(id) !== cp.scope) return; filt.text = ""; cp.reload(); cp.show(id) }
        function onOpenRequested() { cp.takePending() }
        function onUnlockResult(ok) {
            if (!pinDlg.open) return
            pinI.text = ""; pinDlg.bad = !ok
            if (ok) { const f = cp._then; pinDlg.open = false; if (f) f() } else pinI.focusInput()
        }
    }
    Connections { target: win; function onFocusRequested(v) {                                             // pressing Clients always shows the clients
        if (v !== (cp.mine ? "me" : "clients")) return
        if (cp._keep) { cp._keep = false; return }
        cp.home(); if (!cp.mine) Qt.callLater(() => filt.focusInput())
    } }
    Shortcut { enabled: cp.active && !cp.dialogOpen; sequence: "Ctrl+F"; onActivated: cp.focusFilter() }
    Shortcut { enabled: cp.active && !cp.dialogOpen; sequence: "Ctrl+N"; onActivated: cp.selId !== "" ? cp.focusBox("") : allL.item ? allL.item.focusBox() : 0 }
    Shortcut { enabled: cp.active && !cp.dialogOpen; sequence: "Ctrl+Down"; onActivated: cp.step(1) }
    Shortcut { enabled: cp.active && !cp.dialogOpen; sequence: "Ctrl+Up"; onActivated: cp.step(-1) }

    readonly property var groupName: ({client: "", personal: "Accounts and notes", project: "Projects", archived: "Archived"})

    // passwords: ask for the PIN only when something needs it, then carry on with what you clicked
    property var _then: null
    function withPin(fn) { if (secure) { fn(); return } _then = fn; pinI.text = ""; pinDlg.bad = false; pinDlg.open = true; Qt.callLater(() => pinI.focusInput()) }

    // ═════ empty / error ═════
    UiEmpty {
        visible: cp.m.total === 0
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: cp.mine ? 70 : 170 } z: 1
        icon: cp.m.error ? "lock-keyhole" : "users"
        text: cp.m.error ? cp.m.error : cp.m.loaded ? (cp.mine ? "Nothing here yet" : "Add your first client") : "Opening your clients…"
        hint: cp.m.error || !cp.m.loaded ? "" : cp.mine ? "Your own logins, notes and side projects. Everything is encrypted on this laptop." : "Keep each client's logins, jobs, messages and screenshots together. Everything is encrypted on this laptop."
        actionText: cp.m.loaded ? (cp.mine ? "Add" : "Add client") : ""
        onAction: cp.startAdd()
    }

    // ═════ the list ═════
    Item {
        id: list
        visible: cp.m.total > 0 && cp.selId === "" && !cp.jobsView
        anchors { fill: parent; leftMargin: cp.pad; rightMargin: cp.pad; topMargin: cp.mine ? 0 : 28 }
        Item {
            id: lh; width: parent.width; height: cp.mine ? 0 : 40; visible: !cp.mine
            Text { anchors.verticalCenter: parent.verticalCenter; text: "Clients"; color: t.ink; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 6
                UiButton { icon: "shield-check"; variant: "ghost"; text: "Password health"; onClicked: cp.withPin(() => pwDlg.start()) }
                UiButton { icon: "clipboard-list"; variant: "ghost"; text: "Weekly report"; onClicked: repDlg.start("") }
                UiButton { visible: cp.m.open > 0; icon: "list-checks"; variant: "ghost"
                           text: cp.m.open + (cp.m.open === 1 ? " open job" : " open jobs"); onClicked: { filt.text = ""; cp.jobsView = true } }
            }
        }
        UiInput {
            id: filt; anchors { left: parent.left; right: addB.left; rightMargin: 10; top: lh.bottom; topMargin: cp.mine ? 0 : 18 } h: 40; icon: "search"; placeholder: cp.mine ? "Find a login, note or project" : "Find a client, login, job or note"
            onTextChanged: { cp.hl = -1; cp.reload(); if (findL.item) findL.item.reset() }
            onAccepted: if (findL.item) findL.item.run(); else if (cp.hl >= 0 && cp.hl < lm.count) cp.show(lm.get(cp.hl).id)
            Keys.onUpPressed: if (findL.item) findL.item.move(-1); else cp.hl = Math.max(0, cp.hl - lv.cols)
            Keys.onDownPressed: if (findL.item) findL.item.move(1); else cp.hl = cp.hl < 0 ? 0 : Math.min(lm.count - 1, cp.hl + lv.cols)
            sideKeys: true
            onSideKey: (d) => cp.hl = Math.max(0, Math.min(lm.count - 1, cp.hl + d))
        }
        UiButton { id: addB; anchors { right: parent.right; verticalCenter: filt.verticalCenter } size: "lg"; icon: "plus"; text: cp.mine ? "Add" : "Add client"; onClicked: cp.startAdd() }
        Loader { id: findL; anchors { left: parent.left; right: parent.right; top: filt.bottom; topMargin: 8; bottom: parent.bottom } active: cp.searching; sourceComponent: ClientFind { pg: cp; query: filt.text } }
        Flickable {
            id: lv
            visible: !cp.searching
            anchors { left: parent.left; right: parent.right; top: filt.bottom; topMargin: 20; bottom: parent.bottom }
            contentHeight: gcol.height + 24; clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: UiScrollBar {}
            HoverHandler { id: lvHover }
            readonly property int cols: Math.max(1, Math.floor((width + 14) / 284))
            function reveal(it) { const y = it.mapToItem(gcol, 0, 0).y; if (y < contentY) contentY = y; else if (y + it.height > contentY + height) contentY = y + it.height - height }
            Column {
                id: gcol; width: parent.width; spacing: 14
                Repeater {
                    model: cp.groups === "" ? [] : cp.groups.split(",")
                    Column {
                        id: grp
                        required property string modelData
                        width: gcol.width; spacing: 10
                        Text { visible: text !== ""; text: cp.groupName[grp.modelData] || ""; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium; topPadding: 4 }
                        Flow {
                            id: fw; width: parent.width; spacing: 14
                            Repeater {
                                model: lm
                                ClientCard {
                                    required property var model
                                    required property int index
                                    pg: cp; c: model; visible: model.group === grp.modelData; current: cp.hl === index
                                    onCurrentChanged: if (current && visible) lv.reveal(this)
                                    width: Math.floor((fw.width - 14 * (lv.cols - 1)) / lv.cols)
                                    onClicked: cp.show(model.id)
                                    onMenu: (it) => clM.openFor(model, it)
                                }
                            }
                        }
                    }
                }
                UiButton { visible: cp.nArchived > 0; x: -6; text: cp.showArchived ? "Hide archived" : cp.nArchived + " archived"; icon: cp.showArchived ? "chevron-down" : "chevron-right"; size: "sm"; variant: "ghost"; onClicked: cp.showArchived = !cp.showArchived }
            }
        }
    }

    // ═════ one client, or all open jobs: each is its own page ═════
    Item {
        id: right
        visible: cp.m.total > 0 && !list.visible
        anchors { fill: parent; leftMargin: cp.pad; rightMargin: cp.pad; topMargin: cp.mine ? 0 : 24 }
        Loader { id: allL; anchors.fill: parent; active: cp.jobsView && cp.selId === ""; sourceComponent: ClientAll { pg: cp } }
        Loader { id: homeL; anchors.fill: parent; active: cp.selId !== "" && !!cp.d.id; sourceComponent: ClientHome { pg: cp } }
        DropArea {
            anchors.fill: parent; enabled: cp.selId !== "" && !cp.dialogOpen
            onEntered: (e) => { if (!e.hasUrls) e.accepted = false }
            onDropped: (e) => { if (e.hasUrls) clients.addJobFiles(cp.selId, cp.open && cp.open.type === "job" ? cp.open.id : "", JSON.stringify(e.urls.map(u => String(u)))) }
            Rectangle { anchors { fill: parent; bottomMargin: 16 } visible: parent.containsDrag; radius: t.r3; color: Qt.alpha(t.bg, .8); border.width: 1; border.color: t.accent
                        Text { anchors.centerIn: parent; text: cp.open && cp.open.type === "job" ? "Drop to move into this job" : "Drop to move into " + (cp.d.name || ""); color: t.ink; font.pixelSize: t.fsTitle } }
        }
    }

    // ═════ menus ═════
    readonly property var statusItems: [{text: "To do", icon: "circle", action: "todo"}, {text: "Working", icon: "circle-dot", action: "doing"},
                                        {text: "Waiting on them", icon: "hourglass", action: "waiting"}, {text: "Done", icon: "circle-check", action: "done"}]
    function statusMenu(cid, jid, item) { stM.cid = cid; stM.jid = jid; stM.more = false; stM.openAt(item) }
    function jobMenu(cid, jid, item) { stM.cid = cid; stM.jid = jid; stM.more = true; stM.at = item; stM.openAt(item) }
    function whoMenu(cid, jid, item) { whoP.openFor(cid, jid, item) }
    function dueMenu(cid, jid, item) { dueP.openFor(cid, jid, item) }
    ClientWho { id: whoP }
    ClientDue { id: dueP }
    UiMenu {
        id: stM; property string cid: ""; property string jid: ""; property bool more: false
        property string next: ""                         // run after closing, so the picker keeps the keyboard
        property var at: null
        onClosed: { const k = next; next = ""; if (k === "who") cp.whoMenu(cid, jid, at); else if (k === "due") cp.dueMenu(cid, jid, at) }
        width: 210
        items: more ? cp.statusItems.concat([{text: "Give to someone", icon: "user-round", action: "who"}, {text: "Set deadline", icon: "calendar-clock", action: "due"}, {text: "Add to Planner", icon: "list-plus", action: "planner"}, {text: "Delete job", icon: "trash-2", danger: true, action: "delete"}]) : cp.statusItems
        onTriggered: (k) => { if (k === "who" || k === "due") next = k; else if (k === "planner") clients.toPlanner(cid, jid); else if (k === "delete") clients.deleteJob(cid, jid); else clients.setStatus(cid, jid, k) }
    }
    // everything you can do to a client: right-click it in the list, or ⋯ on its page
    function clientMenu(item) { clM.openFor({id: d.id, sites: (d.sites || []).map(s => s.url).join("\n"), siteNames: (d.sites || []).map(s => s.name).join("\n"), status: d.status}, item) }
    // websites: one opens straight away, several ask which
    function siteList(c) { if (!c.sites) return []; const n = c.siteNames.split("\n"); return c.sites.split("\n").map((u, i) => ({url: u, name: n[i]})) }
    function siteItems(l) { return l.map(s => ({text: s.name, icon: "arrow-up-right", action: "url:" + s.url})) }
    function openSite(id, l, item) { if (l.length === 1) clients.openUrl(l[0].url); else if (l.length > 1) { siM.cid = id; siM.urls = l; siM.openAt(item) } }
    function addSite() { edDlg.start(); edDlg.more() }
    UiMenu {
        id: siM; property string cid: ""; property var urls: []
        width: 270
        items: cp.siteItems(urls).concat([{text: "Add or change websites", icon: "pencil", action: "edit"}])
        onTriggered: (k) => { if (k !== "edit") clients.openUrl(k.slice(4)); else { filt.text = ""; if (cp.selId !== cid) cp.show(cid); edDlg.start() } }
    }
    function moveScope(id) { if (selId === id) show(""); clients.update(id, JSON.stringify({kind: mine ? "client" : "project"})) }
    UiMenu {
        id: clM
        property var c: ({id: "", list: [], status: "active"})
        width: c.list.length > 1 ? 270 : 230
        function openFor(x, item) { c = {id: x.id, list: cp.siteList(x), status: x.status}; openAt(item) }
        items: (c.list.length === 1 ? [{text: "Open website", icon: "arrow-up-right", action: "url:" + c.list[0].url}] : cp.siteItems(c.list.slice(0, 5)))
            .concat([{text: "Edit details", icon: "pencil", action: "edit"}])
            .concat(cp.mine ? [] : [{text: "This week's update", icon: "clipboard-list", action: "report"}])
            .concat(c.status === "archived" ? [{text: "Take out of archive", icon: "undo-2", action: "active"}] : [{text: "Archive", icon: "archive", action: "archived"}])
            .concat([{text: cp.mine ? "This is a client" : "Not a client, move to Me", icon: cp.mine ? "users" : "user-round", action: "scope"}])
            .concat(c.list.length ? [{text: c.list.length > 1 ? "Watch their uptime" : "Watch this site's uptime", icon: "activity", action: "monitor"}] : [])
            .concat(cp.m.trash > 0 ? [{text: "Restore last deleted", icon: "undo-2", action: "restore"}] : [])
            .concat([{text: cp.mine ? "Delete" : "Delete client", icon: "trash-2", danger: true, action: "delete"}])
        onTriggered: (k) => {
            if (k.startsWith("url:")) clients.openUrl(k.slice(4))
            else if (k === "monitor") { clients.monitor(c.id); if (c.id === cp.selId) cp.ex = JSON.parse(clients.extras(c.id)) }
            else if (k === "restore") clients.restoreLast()
            else if (k === "report") repDlg.start(c.id)
            else if (k === "scope") cp.moveScope(c.id)
            else if (k === "edit") { filt.text = ""; if (cp.selId !== c.id) cp.show(c.id); edDlg.start() }
            else if (k === "delete") { filt.text = ""; if (cp.selId !== c.id) cp.show(c.id); delDlg.open = true }
            else clients.update(c.id, JSON.stringify({status: k}))
        }
    }

    // ═════ dialogs ═════
    component Label: Text { color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
    component Field: Column {
        id: fd
        property string label: ""
        property alias text: fi.text
        property alias box: fi
        property string placeholder: ""
        property string icon: ""
        signal accepted()
        spacing: 6
        Label { text: fd.label }
        UiInput { id: fi; width: fd.width; placeholder: fd.placeholder; icon: fd.icon; onAccepted: fd.accepted() }
    }
    component KindPick: UiSegmented { property bool all: true
        model: (all ? [["client", "Client", "users"]] : []).concat([["project", "My project", "folder-git-2"], ["personal", "My account or notes", "key-round"]]) }
    ClientDialog {
        id: pinDlg; anchors.fill: parent; title: "Enter your PIN"; icon: "lock-keyhole"; okText: "Unlock"; okEnabled: pinI.text !== ""; boxW: 380; hint: bad ? "Wrong PIN, try again" : "Stays open for 10 minutes"
        property bool bad: false
        onAccepted: if (pinI.text !== "") clients.unlock(pinI.text)
        onOpenChanged: if (!open) { pinI.text = ""; cp._then = null }
        UiInput { id: pinI; width: parent.width; placeholder: "PIN"; clearable: false; input.echoMode: TextInput.Password; onAccepted: pinDlg.accepted() }
    }

    ClientDialog {
        id: addDlg; anchors.fill: parent; anchors.bottomMargin: 0; title: cp.mine ? "Add an account or project" : "Add a client"; icon: "plus"; okText: "Add"; okEnabled: addName.text.trim() !== ""
        onAccepted: { if (addName.text.trim() === "") return; clients.add(addName.text, cp.addKind); open = false }
        KindPick { visible: cp.mine; all: false; current: cp.addKind; onPicked: (k) => cp.addKind = k }
        UiInput { id: addName; width: parent.width; placeholder: cp.addKind === "client" ? "Client name or website" : "Name"; onAccepted: addDlg.accepted() }
    }
    ClientReport { id: repDlg; anchors.fill: parent }
    ClientPwHealth { id: pwDlg; anchors.fill: parent }
    ClientDialog {
        id: delDlg; anchors.fill: parent; title: "Delete " + (cp.d.name || "") + "?"; icon: "trash-2"; okText: "Delete"; hint: ""; boxW: 440
        onAccepted: { const i = cp.selId; open = false; cp.show(""); clients.remove(i) }
        Text { width: parent.width; wrapMode: Text.Wrap; color: t.ink2; font.pixelSize: t.fsBody; lineHeight: 1.3
               text: "Its jobs, logins, messages and files go with it. You can restore it for 30 days by right-clicking any client." }
    }
    ClientDialog {
        id: edDlg; anchors.fill: parent; title: "Edit details"
        property string kind: "client"
        property string project: ""
        property var projs: []
        property var sites: [""]                         // what is typed in the website fields
        function more() { sites = sites.filter(s => s.trim() !== "").concat([""]); Qt.callLater(() => { const f = sR.itemAt(sites.length - 1); f.focusInput(); sF.contentY = Math.max(0, sF.contentHeight - sF.height) }) }
        function start() {
            eN.text = cp.d.name; sites = cp.d.sites.length ? cp.d.sites.map(s => s.url.replace(/^https:\/\//, "")) : [""]; eC.text = cp.d.contact; eE.text = cp.d.email; eP.text = cp.d.phone; kind = cp.d.kind; project = cp.d.project
            projs = JSON.parse(proj.list()).map(p => ({text: p.name, icon: "folder-git-2", action: p.path})).slice(0, 14)
            for (const f of [eC, eE, eP]) f.box.input.cursorPosition = 0
            open = true; Qt.callLater(() => eN.box.focusInput())
        }
        onAccepted: {
            clients.update(cp.selId, JSON.stringify({name: eN.text, sites: sites, contact: eC.text, email: eE.text, phone: eP.text, kind: kind, project: project}))
            cp.ex = JSON.parse(clients.extras(cp.selId)); open = false
        }
        KindPick { current: edDlg.kind; onPicked: (k) => edDlg.kind = k }
        Field { id: eN; width: parent.width; label: "Name"; onAccepted: edDlg.accepted() }
        Label { text: edDlg.sites.length > 1 ? "Websites" : "Website" }
        Flickable {
            id: sF; width: parent.width; height: Math.min(contentHeight, 150); contentHeight: sG.height; clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: UiScrollBar {}
            Flow {
                id: sG; width: parent.width; spacing: 9
                Repeater {
                    id: sR; model: edDlg.sites.length
                    UiInput { required property int index; width: (sG.width - 9) / 2; placeholder: index ? "another-site.com" : "client.com"
                              Component.onCompleted: { text = edDlg.sites[index] || ""; input.cursorPosition = 0 }
                              Connections { target: edDlg; function onSitesChanged() { const s = edDlg.sites[index]; if (s !== undefined && s !== text) text = s } }
                              onTextChanged: if (edDlg.sites[index] !== text) edDlg.sites[index] = text
                              onAccepted: edDlg.accepted() }
                }
                UiButton { height: 36; text: "Add website"; icon: "plus"; variant: "ghost"; onClicked: edDlg.more() }
            }
        }
        Row { width: parent.width; spacing: 12
              Field { id: eC; width: (parent.width - 24) * .28; label: "Contact person"; onAccepted: edDlg.accepted() }
              Field { id: eE; width: (parent.width - 24) * .44; label: "Email"; onAccepted: edDlg.accepted() }
              Field { id: eP; width: (parent.width - 24) * .28; label: "Phone"; onAccepted: edDlg.accepted() } }
        Label { text: "Code project" }
        Row {
            spacing: 8
            UiButton { id: pB; text: edDlg.project ? edDlg.project.split("/").pop() : "Link a project"; icon: "folder-git-2"; enabled: edDlg.projs.length > 0; onClicked: pM.openAt(pB) }
            UiButton { visible: edDlg.project !== ""; text: "Unlink"; variant: "ghost"; onClicked: edDlg.project = "" }
            Text { anchors.verticalCenter: parent.verticalCenter; text: "Its tracked hours count for this client"; color: t.ink3; font.pixelSize: t.fsSmall }
        }
        UiMenu { id: pM; width: 280; items: edDlg.projs; onTriggered: (k) => edDlg.project = k }
    }
    ClientDialog {
        id: lgDlg; anchors.fill: parent; title: lid === "" ? "Add login" : "Edit login"; icon: "key-round"
        property string lid: ""
        property bool had: false
        function start(l) {
            lid = l ? l.id : ""; had = !!l && l.has
            gL.text = l ? l.label : ""; gU.text = l ? l.url : ""; gN.text = l ? l.user : ""; gP.text = ""; gO.text = l ? l.note : ""
            open = true; Qt.callLater(() => gL.box.focusInput())
        }
        onAccepted: {
            const f = {id: lid, label: gL.text, url: gU.text, user: gN.text, note: gO.text}
            if (gP.text !== "") f.secret = gP.text
            clients.saveLogin(cp.selId, JSON.stringify(f)); gP.text = ""; open = false
        }
        Row { width: parent.width; spacing: 12
              Field { id: gL; width: (parent.width - 12) / 2; label: "Name"; placeholder: "WordPress"; onAccepted: lgDlg.accepted() }
              Field { id: gU; width: (parent.width - 12) / 2; label: "Login page or ssh command"; placeholder: "client.com/wp-admin"; onAccepted: lgDlg.accepted() } }
        Row { width: parent.width; spacing: 12
              Field { id: gN; width: (parent.width - 12) / 2; label: "Username or email"; onAccepted: lgDlg.accepted() }
              Field { id: gP; width: (parent.width - 12) / 2; label: "Password"; placeholder: lgDlg.had ? "Leave empty to keep it" : ""; box.input.echoMode: TextInput.Password; onAccepted: lgDlg.accepted() } }
        Field { id: gO; width: parent.width; label: "Note"; placeholder: "Sends a code by text, account number…"; onAccepted: lgDlg.accepted() }
    }
}
