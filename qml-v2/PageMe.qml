// Me — the personal hub: identity header · Documents (encrypted locker) · Accounts & projects (your own entries from clients.py) · CV · Portfolio. Backend: docs.py (ctx `docs`).
// The locker locks when the window hides and after 10 min idle (Brain PIN); nothing runs while it isn't on screen.
import QtQuick

Item {
    id: me
    readonly property bool deep: sub === "mine" && !!mineL.item && mineL.item.selId !== ""      // one of your entries is open: it gets the whole page
    property bool active: false
    property string sub: docs.startSub()
    property var meta: ({cats: {}, cv: [], pfDocs: [], categories: [], locked: false, pin: false, loaded: false, total: 0})
    property bool pinBad: false
    property bool pinBusy: false
    property string who: "Me"
    readonly property bool gated: !!meta.locked && sub !== "portfolio" && sub !== "mine"      // "mine" asks for the PIN itself, per password
    function reload() { meta = JSON.parse(docs.meta()) }
    function editDoc(row) { if (!row) return; editor.cats = meta.categories; editor.openFor(row) }
    function focusMain() {
        if (!me.active) return
        if (me.gated) Qt.callLater(() => vault.focusPin())
        else if (me.sub === "documents") Qt.callLater(() => documents.focusSearch())
    }
    function loadWho() {
        try { const b = JSON.parse(ai.brain()); who = (b.userName || "").trim() || "Me" } catch (e) { who = "Me" }
    }

    onActiveChanged: if (active) { docs.activate(); reload(); loadWho(); focusMain() }
    onGatedChanged: focusMain()
    function wanted() { if (clients.hasPending("mine")) sub = "mine" }
    Component.onCompleted: { wanted(); for (const a of Qt.application.arguments) if (a === "--me=mine") sub = "mine" }      // arg: dev renders only
    Connections { target: clients; function onOpenRequested() { me.wanted() } }
    Connections {
        target: docs
        function onChanged() { me.reload() }
        function onUnlockResult(ok) { me.pinBusy = false; me.pinBad = !ok; if (ok) vault.clear(); else vault.selectAll() }
    }
    Connections {
        target: win
        function onVisibleChanged() { if (!win.visible) { docs.lock(); editor.close() } }
        function onFocusRequested(v) { if (v === "me") me.focusMain() }
    }

    // ── header: identity + security readout ──
    Item {
        id: head; visible: !me.deep
        x: 36; y: 28; width: parent.width - 72; height: 62
        Row {
            id: idRow
            spacing: 16
            Rectangle {                                            // monogram in a hairline ring
                width: 52; height: 52; radius: 26; color: Qt.alpha(t.ink, .035); border.width: 1; border.color: t.lineStrong
                anchors.verticalCenter: parent.verticalCenter
                Text { anchors.centerIn: parent; text: me.who === "Me" ? "" : me.who.charAt(0).toUpperCase(); color: t.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
                UiIcon { anchors.centerIn: parent; visible: me.who === "Me"; name: "user-round"; size: 22; color: t.ink2 }
                Rectangle {                                        // lock state pip
                    width: 18; height: 18; radius: 9; x: parent.width - 16; y: parent.height - 16
                    color: t.surface
                    Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7
                                color: me.meta.locked ? Qt.alpha(t.ink, .10) : Qt.alpha(t.success, .18)
                                UiIcon { anchors.centerIn: parent; name: me.meta.locked ? "lock" : "lock-open"; size: 9; color: me.meta.locked ? t.ink2 : t.success } }
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Text { text: me.who; color: t.ink; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
                Row {
                    spacing: 10
                    Text { color: t.ink3; font.pixelSize: t.fsBody
                           text: me.meta.locked ? "Locker sealed" : !me.meta.loaded ? (me.meta.error ? "Locker unavailable" : "Opening the locker…")
                                 : me.meta.total + (me.meta.total === 1 ? " document" : " documents") + " in your locker" }
                    Rectangle { width: 3; height: 3; radius: 1.5; color: t.ink4; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "encrypted at rest"; color: t.ink3; font.pixelSize: t.fsBody }
                    Rectangle { visible: (me.meta.expiring || 0) > 0 && !me.meta.locked; width: 3; height: 3; radius: 1.5; color: t.ink4; anchors.verticalCenter: parent.verticalCenter }
                    Text { visible: (me.meta.expiring || 0) > 0 && !me.meta.locked; text: me.meta.expiring + " expiring soon"; color: t.warning; font.pixelSize: t.fsBody }
                }
            }
        }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8
            UiBadge { visible: !!me.meta.busy; text: (me.meta.busy || "").charAt(0).toUpperCase() + (me.meta.busy || "").slice(1) + "…"; icon: "loader-circle"; tone: "info"
                      anchors.verticalCenter: parent.verticalCenter }
            UiButton { visible: !!me.meta.pin && !me.meta.locked; text: "Lock"; icon: "lock"; variant: "ghost"
                       onClicked: { docs.lock(); win.say("Documents locked") } }
            UiButton { visible: me.sub === "documents" && !me.gated; text: "Add documents"; icon: "plus"; variant: "primary"; enabled: !!me.meta.loaded
                       onClicked: documents.pickAdd() }
        }
    }

    // ── sub-views + auto-lock readout ──
    UiSegmented {
        id: segs; visible: !me.deep
        x: 36; anchors { top: head.bottom; topMargin: 22 }
        model: [["documents", "Documents", "folder-lock", (me.meta.expiring || 0) > 0 && !me.meta.locked ? me.meta.expiring : 0],
                ["mine", "Accounts & projects", "key-round"], ["cv", "CV", "file-badge"], ["portfolio", "Portfolio", "layers"]]
        current: me.sub
        onPicked: (k) => me.sub = k
    }
    Row {
        visible: !me.deep
        anchors { right: parent.right; rightMargin: 36; verticalCenter: segs.verticalCenter }
        spacing: 10
        Row {
            visible: !me.meta.pin && !!me.meta.loaded
            spacing: 6; anchors.verticalCenter: parent.verticalCenter
            UiIcon { name: "triangle-alert"; size: 13; color: t.warning; anchors.verticalCenter: parent.verticalCenter }
            Text { text: me.width > 900 ? "No PIN — anyone at this desk can open these." : "No PIN set"; color: t.warning; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            UiButton { text: "Set a PIN"; size: "sm"; variant: "ghost"; onClicked: win.go("ai"); anchors.verticalCenter: parent.verticalCenter }
        }
        Text { visible: !!me.meta.pin; anchors.verticalCenter: parent.verticalCenter
               text: "auto-lock  10:00 idle · on hide"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
    }

    // ── content ──
    Item {
        id: area
        anchors { left: parent.left; right: parent.right; top: me.deep ? parent.top : segs.bottom; bottom: parent.bottom; leftMargin: 36; rightMargin: 36; topMargin: me.deep ? 24 : 20; bottomMargin: 20 }
        MeDocuments { id: documents; anchors.fill: parent; visible: me.sub === "documents" && !me.gated
                      active: me.active && me.sub === "documents" && !me.gated; meta: me.meta; onEdit: (row) => me.editDoc(row) }
        Loader { id: mineL; anchors.fill: parent; visible: me.sub === "mine"; active: visited; property bool visited: false
                 readonly property bool cur: me.sub === "mine"; onCurChanged: if (cur) visited = true
                 Component.onCompleted: if (cur) visited = true
                 sourceComponent: PageClients { scope: "mine"; pad: 0; active: me.active && me.sub === "mine" } }
        MeCV { anchors.fill: parent; visible: me.sub === "cv" && !me.gated
               active: me.active && me.sub === "cv" && !me.gated; meta: me.meta; onEdit: (row) => me.editDoc(row) }
        MePortfolio { anchors.fill: parent; visible: me.sub === "portfolio"
                      active: me.active && me.sub === "portfolio"; meta: me.meta; onEdit: (row) => me.editDoc(row) }
        MeVault { id: vault; anchors.fill: parent; visible: me.gated; pinBad: me.pinBad; pinBusy: me.pinBusy
                  onTyped: me.pinBad = false
                  onSubmit: (p) => { me.pinBusy = true; docs.unlock(p) } }
    }

    MeEdit { id: editor; anchors.fill: parent; z: 10 }
}
