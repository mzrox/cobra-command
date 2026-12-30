// Clients › one client's page: header, the one box, and only the blocks that have something in them (fold or move them).
// Clicking a job opens it here with the logins beside it; a note or message gets the whole page. ← steps back.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: home
    property var pg
    readonly property var d: pg.d
    readonly property int gap: 12
    readonly property real sideW: Math.max(236, Math.min(380, width * .37))
    function focusBox(k) { box.focusBox(k) }
    function setBox(s) { box.setText(s) }

    // ── header ──
    Item {
        id: hd
        width: parent.width; height: 48
        UiIconButton { id: bk; icon: "arrow-left"; tip: "Back  Esc"; box: 34; iconSize: 18; x: -6; anchors.verticalCenter: parent.verticalCenter; onClicked: home.pg.back() }
        Column {
            anchors { left: bk.right; leftMargin: 10; right: ha.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 6
            Text { width: parent.width; text: home.d.name || ""; color: t.ink; font.pixelSize: 21; font.weight: Font.DemiBold; font.letterSpacing: -0.3; elide: Text.ElideRight }
            Row {
                spacing: 14
                component Fact: Row {
                    id: fc
                    property string icon: ""
                    property string text: ""
                    property string tip: ""
                    property color tone: t.ink3
                    signal clicked()
                    visible: text !== ""; spacing: 5
                    UiIcon { name: fc.icon || "circle"; size: 13; color: fh.hovered && fc.tip ? t.ink : fc.tone; anchors.verticalCenter: parent.verticalCenter }
                    Text { id: ft; text: fc.text; color: fh.hovered && fc.tip ? t.ink : fc.tone === t.ink3 ? t.ink2 : fc.tone; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter
                           HoverHandler { id: fh; cursorShape: fc.tip ? Qt.PointingHandCursor : Qt.ArrowCursor }
                           MouseArea { anchors.fill: parent; anchors.margins: -5; enabled: fc.tip !== ""; onClicked: fc.clicked() }
                           UiTooltip { target: ft; text: fc.tip; shown: fh.hovered && fc.tip !== "" } }
                }
                Fact { icon: "user-round"; text: home.d.contact || "" }
                Fact { icon: "mail"; text: home.d.email || ""; tip: "Copy email"; onClicked: clients.copyText(home.d.email, "email") }
                Fact { icon: "phone"; text: home.d.phone || ""; tip: "Copy phone"; visible: text !== "" && home.width > 600; onClicked: clients.copyText(home.d.phone, "phone number") }
                Fact { icon: "timer"; text: home.pg.ex.week ? home.pg.ex.week + " this week" : "" }
                Fact { icon: "circle-alert"; text: home.pg.ex.site !== "down" ? "" : (home.d.sites || []).length > 1 ? home.pg.ex.siteName + " is down" : "Site is down"; tone: t.danger; tip: "Open the site"; onClicked: clients.openUrl(home.pg.ex.siteUrl) }
                Fact { icon: "plus"; text: !home.d.host && !home.d.email && !home.d.contact && home.d.kind === "client" ? "Add website and contact" : ""; tip: "Edit details"; onClicked: home.pg.editDetails() }
            }
        }
        Row {
            id: ha
            anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 4
            UiButton { id: wb; readonly property int n: (home.d.sites || []).length; visible: n > 0; text: n > 1 ? n + " websites" : "Website"; icon: n > 1 ? "globe" : "arrow-up-right"; onClicked: home.pg.openSite(home.d.id, home.d.sites, wb) }
            UiButton { visible: !!home.d.project; text: "Code"; icon: "code-xml"; onClicked: { clients.openCode(home.pg.selId); win.hideWin() } }
            UiIconButton { id: moreB; icon: "ellipsis"; tip: "More"; box: 32; onClicked: home.pg.clientMenu(moreB) }
        }
    }
    ClientSmart { id: box; pg: home.pg; visible: !home.pg.open; width: parent.width; onAddKind: (k) => k === "shot" ? clients.pasteImage(home.pg.selId) : k === "site" ? home.pg.addSite() : home.add(k)
                   anchors { top: hd.bottom; topMargin: 14 } z: 2 }

    // ── columns ──
    Component { id: cJobs; ClientJobs { pg: home.pg } }
    Component { id: cLogins; ClientLogins { pg: home.pg } }
    Component { id: cNotes; ClientRows { pg: home.pg; type: "note"; rows: home.pg.notesM } }
    Component { id: cMessages; ClientRows { pg: home.pg; type: "message"; rows: home.pg.messagesM } }
    Component { id: cFiles; ClientFiles { pg: home.pg } }
    readonly property var meta: ({
        jobs: {title: home.pg.mine ? "To do" : "Jobs", icon: "list-checks", comp: cJobs, tip: home.pg.mine ? "Add a task" : "Add job"}, logins: {title: "Logins", icon: "key-round", comp: cLogins, tip: "Add login"},
        notes: {title: "Notes", icon: "notebook-text", comp: cNotes, tip: "New note"}, messages: {title: "Messages", icon: "message-square", comp: cMessages, tip: "New message"},
        files: {title: "Files", icon: "paperclip", comp: cFiles, tip: "Add files"}})
    function count(k) { return k === "jobs" ? (d.jobs || []).filter(j => j.status !== "done").length : (d[k] || []).length }
    function add(k) {
        if (k === "jobs") box.focusBox("job"); else if (k === "logins") pg.editLogin(null); else if (k === "notes") pg.newNote()
        else if (k === "messages") pg.newMessage(); else clients.pickFiles(pg.selId)
    }
    component Col: Flickable {
        id: cf
        property var h                                    // inline components can't see ids outside themselves
        property string name: ""
        property alias panels: rp
        readonly property string order: h.pg.ui[name].filter(k => (h.d[k] || []).length > 0 && (name === "main" || !h.pg.open || k === "logins")).join(",")      // blocks are rebuilt only when the order changes
        contentHeight: cc.height + 20; clip: true; boundsBehavior: Flickable.StopAtBounds; interactive: h.drag === ""
        C.ScrollBar.vertical: UiScrollBar {}
        Column {
            id: cc; width: parent.width; spacing: cf.h.gap
            Repeater {
                id: rp
                model: cf.order === "" ? [] : cf.order.split(",")
                ClientPanel {
                    id: pnl
                    required property string modelData
                    readonly property var mt: cf.h.meta[modelData]
                    width: cc.width; home: cf.h; key: modelData; title: mt.title; icon: mt.icon; count: String(cf.h.count(modelData)); addTip: mt.tip
                    onAdd: cf.h.add(modelData)
                    Loader { width: parent.width; active: !pnl.folded; sourceComponent: pnl.mt.comp }
                }
            }
        }
    }
    readonly property bool lone: pg.open ? (pg.open.type !== "job" || sideC.order === "") : (mainC.order === "" || sideC.order === "")      // only one column has anything
    readonly property real topY: pg.open ? hd.height + 16 : box.y + box.height + 16
    Col { id: mainC; h: home; name: "main"; visible: !home.pg.open && order !== ""; y: home.topY; width: home.lone ? parent.width : parent.width - home.sideW - home.gap; height: parent.height - y }
    Col { id: sideC; h: home; name: "side"; visible: order !== "" && (!home.pg.open || !home.lone); y: home.topY; height: parent.height - y
          x: home.lone ? 0 : parent.width - width; width: home.lone ? parent.width : home.sideW }
    UiEmpty { visible: !home.pg.open && mainC.order === "" && sideC.order === ""; anchors { horizontalCenter: parent.horizontalCenter; top: box.bottom; topMargin: 70 } icon: "plus"
              text: "Nothing here yet"; hint: "Type or paste into the box: a job, a login, a note. Or drop a file." }
    Loader {
        id: opL
        y: home.topY; height: parent.height - y - 20; width: home.lone ? parent.width : parent.width - home.sideW - home.gap
        property var what: home.pg.open                  // a fresh view per item: nothing can be saved into the wrong one
        onWhatChanged: swap()
        Component.onCompleted: swap()
        function swap() { source = ""; if (what) setSource("ClientOpen.qml", {pg: home.pg, cid: home.pg.selId, type: what.type, iid: what.id}) }
    }

    // ── moving blocks ──
    property string drag: ""
    property string dragTitle: ""
    property string toCol: ""
    property int toIdx: 0
    function startDrag(k, title) { drag = k; dragTitle = title }
    function moveDrag(x, y) {
        ghost.x = x - 24; ghost.y = y - 16
        const side = pg.open || (lone ? x > width * .63 : x > sideC.x - gap / 2), c = side && !(lone && sideC.order === "") ? sideC : mainC.order === "" ? sideC : mainC
        let i = 0, ly = c.y + 1
        for (let k = 0; k < c.panels.count; k++) {
            const p = c.panels.itemAt(k); if (p.key === drag) continue
            const r = p.mapToItem(home, 0, 0).y
            if (y > r + Math.min(p.height, 160) / 2) { i++; ly = r + p.height + gap / 2 } else { ly = r - gap / 2; break }
        }
        toCol = side ? "side" : "main"; toIdx = i
        line.x = lone ? (side ? width - sideW : 0) : c.x; line.width = lone ? (side ? sideW : width - sideW - gap) : c.width; line.y = Math.max(c.y - 2, Math.min(home.height - 4, ly - 1))
    }
    function endDrag(ok) { const k = drag, c = toCol, i = toIdx; drag = ""; if (ok && c !== "") Qt.callLater(() => pg.dropPanel(k, c, i)); toCol = "" }
    Rectangle { id: line; visible: home.drag !== "" && home.toCol !== ""; height: 2; radius: 1; color: t.accent; z: 5 }
    Rectangle {
        id: ghost; visible: home.drag !== ""; z: 6; width: gt.implicitWidth + 32; height: 34; radius: t.r2; color: t.overlay; border.width: 1; border.color: Qt.alpha(t.accent, .6)
        Text { id: gt; anchors.centerIn: parent; text: home.dragTitle; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium }
    }
    function panelMenu(k, item) { pM.key = k; pM.openAt(item) }
    UiMenu {
        id: pM; property string key: "jobs"
        width: 210
        readonly property bool inMain: home.pg.ui.main.indexOf(key) >= 0
        items: [{text: home.pg.ui.closed.indexOf(key) >= 0 ? "Unfold" : "Fold", icon: "chevron-down", action: "fold"}, {text: "Move up", icon: "arrow-up", action: "up"}, {text: "Move down", icon: "arrow-down", action: "down"},
                {text: inMain ? "Move to the right" : "Move to the left", icon: inMain ? "arrow-right" : "arrow-left", action: "side"}, {text: "Reset all blocks", icon: "rotate-ccw", action: "reset"}]
        onTriggered: (a) => {
            const col = inMain ? "main" : "side", i = home.pg.ui[col].indexOf(key)
            if (a === "fold") home.pg.toggleClosed(key); else if (a === "reset") home.pg.setUi(home.pg.mine ? {main: ["logins", "notes"], side: ["jobs", "files"], closed: []} : {main: ["jobs", "messages"], side: ["logins", "notes", "files"], closed: []})
            else if (a === "side") home.pg.dropPanel(key, inMain ? "side" : "main", 99); else home.pg.dropPanel(key, col, i + (a === "up" ? -1 : 1))
        }
    }
}
