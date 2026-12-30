// Apps: every open window, grouped by app. Click a window to go to it; the pin sticks it on top of everything; × closes it.
// Backend: openapps.py (`openapps`), which only listens to the desktop while this page is on screen.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: ap
    property bool active: false
    readonly property int pad: 36
    property var d: ({loaded: false, bad: false, desks: 1, apps: []})
    property var winOf: ({})                             // window id → {w, app}
    property var opened: ({})                            // apps showing all their windows
    property string hl: ""                               // keyboard highlight: a window id
    readonly property string q: filt.text.trim().toLowerCase()
    readonly property int cap: 6                         // windows shown per app before "more"
    readonly property var shown: {                       // [{key, app, wins, more}] after the filter
        const out = []
        for (const a of d.apps) {
            const ws = q === "" || a.name.toLowerCase().indexOf(q) >= 0 ? a.wins : a.wins.filter(w => w.title.toLowerCase().indexOf(q) >= 0)
            if (!ws.length) continue
            const all = opened[a.key] || q !== "" || ws.length <= cap + 1
            out.push({key: a.key, app: a, wins: all ? ws : ws.slice(0, cap), more: all ? 0 : ws.length - cap})
        }
        return out
    }
    readonly property var byKey: { const m = {}; for (const s of shown) m[s.key] = s; return m }
    readonly property var flat: { const l = []; for (const s of shown) for (const w of s.wins) l.push(w.id); return l }
    readonly property var stuck: { const l = []; for (const a of d.apps) for (const w of a.wins) if (w.top) l.push(w.id); return l }
    readonly property string stuckIds: stuck.join(",")
    readonly property int total: d.apps.reduce((n, a) => n + a.wins.length, 0)

    function reload() {
        d = JSON.parse(openapps.list())
        const m = {}; for (const a of d.apps) for (const w of a.wins) m[w.id] = {w: w, app: a}
        winOf = m
        if (hl !== "" && !m[hl]) hl = ""
        if (pop.visible && !m[pop.wid]) pop.close()
    }
    onActiveChanged: { if (!active) { pop.close(); wM.close(); aM.close() } openapps.watch(active); if (active) reload() }
    Component.onCompleted: reload()
    Connections { target: openapps; function onChanged() { ap.reload() } }
    Connections { target: win; function onFocusRequested(v) { if (v === "apps") { filt.text = ""; ap.hl = ""; ap.opened = {}; lv.contentY = 0; Qt.callLater(filt.focusInput) } } }

    function go(id) { openapps.switchTo(id); win.hideWin() }
    function pin(id, item) { const w = winOf[id]; if (!w) return; if (w.w.top) openapps.unstick(id); else { openapps.toggleStick(id); if (item) pop.openFor(id, item) } }
    function move(k) { const i = flat.indexOf(hl); hl = flat.length ? flat[Math.max(0, Math.min(flat.length - 1, i < 0 ? (k > 0 ? 0 : flat.length - 1) : i + k))] : "" }
    function reveal(it) { lv.reveal(it) }
    function expand(key) { opened = Object.assign({}, opened, {[key]: true}) }
    readonly property string target: hl !== "" && flat.indexOf(hl) >= 0 ? hl : q !== "" && flat.length ? flat[0] : ""      // what ↵ opens
    Shortcut { enabled: ap.active && ap.target !== ""; sequence: "Ctrl+P"; onActivated: ap.pin(ap.target, null) }
    Shortcut { enabled: ap.active && ap.target !== ""; sequence: "Ctrl+W"; onActivated: openapps.close(ap.target) }

    // ── header ──
    Item {
        id: head
        x: ap.pad; y: 28; width: ap.width - ap.pad * 2; height: 40
        Text { id: h1; anchors.verticalCenter: parent.verticalCenter; text: "Apps"; color: t.ink; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
        Text { anchors { left: h1.right; leftMargin: 14; baseline: h1.baseline } visible: ap.total > 0; color: t.ink3; font.pixelSize: t.fsBody
               text: ap.d.apps.length + " open" + (ap.total > ap.d.apps.length ? "  ·  " + ap.total + " windows" : "") }
    }
    UiInput {
        id: filt
        anchors { left: head.left; right: head.right; top: head.bottom; topMargin: 18 } h: 40; icon: "search"; placeholder: "Find an open app or window"
        onTextChanged: ap.hl = ""
        onAccepted: if (ap.target !== "") ap.go(ap.target)
        Keys.onUpPressed: ap.move(-1)
        Keys.onDownPressed: ap.move(1)
    }

    // ── what is stuck ──
    Rectangle {
        id: st
        visible: ap.stuck.length > 0
        anchors { left: head.left; right: head.right; top: filt.bottom; topMargin: 16 }
        height: visible ? sf.height + 20 : 0; radius: t.r3; color: Qt.alpha(t.accent, .05); border.width: 1; border.color: Qt.alpha(t.accent, .22)
        Row { id: sl; x: 14; y: 10; height: 34; spacing: 8
              UiIcon { name: "pin"; size: 14; color: t.accent; anchors.verticalCenter: parent.verticalCenter }
              Text { text: "Stuck on top"; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter } }
        Flow {
            id: sf
            anchors { left: sl.right; leftMargin: 14; right: parent.right; rightMargin: 10; top: parent.top; topMargin: 10 } spacing: 6
            Repeater {
                model: ap.stuckIds === "" ? [] : ap.stuckIds.split(",")
                Rectangle {
                    id: chip
                    required property string modelData
                    readonly property var o: ap.winOf[modelData] || ({w: {title: ""}, app: {icon: ""}})
                    width: Math.min(sf.width, ci.width + ct.width + cb.width + 30); height: 34; radius: t.r2
                    color: cma.pressed ? Qt.lighter(t.raised, 1.25) : chh.hovered ? Qt.lighter(t.raised, 1.14) : t.raised
                    HoverHandler { id: chh; cursorShape: Qt.PointingHandCursor }
                    MouseArea { id: cma; anchors.fill: parent; onClicked: ap.go(chip.modelData) }
                    Image { id: ci; x: 9; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; sourceSize: Qt.size(36, 36); source: "image://icon/" + chip.o.app.icon }
                    Text { id: ct; anchors { left: ci.right; leftMargin: 8; verticalCenter: parent.verticalCenter } width: Math.min(implicitWidth, 190); elide: Text.ElideRight; textFormat: Text.PlainText
                           text: chip.o.w.title; color: t.ink; font.pixelSize: t.fsSmall }
                    Row { id: cb; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                          UiIconButton { id: pb; icon: "picture-in-picture-2"; tip: "Put it in a corner"; box: 26; iconSize: 14; onClicked: pop.openFor(chip.modelData, pb) }
                          UiIconButton { icon: "pin-off"; tip: "Unstick"; box: 26; iconSize: 14; onClicked: openapps.unstick(chip.modelData) } }
                }
            }
        }
    }

    // ── the apps ──
    Flickable {
        id: lv
        anchors { left: head.left; right: head.right; top: st.visible ? st.bottom : filt.bottom; topMargin: 16; bottom: parent.bottom }
        contentHeight: grid.tall + 24; clip: true; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}
        function reveal(it) { const y = it.mapToItem(grid, 0, 0).y; if (y < contentY) contentY = Math.max(0, y - 12); else if (y + it.height > contentY + height) contentY = y + it.height - height + 12 }
        Item {
            id: grid
            width: parent.width; height: tall
            readonly property int gap: 14
            readonly property int cols: Math.max(1, Math.floor((width + gap) / 306))
            readonly property real cw: Math.floor((width - gap * (cols - 1)) / cols)
            readonly property var place: {                // each card goes to the shortest column; heights are known, so nothing settles in late
                const h = [], at = {}; for (let i = 0; i < cols; i++) h.push(0)
                for (const s of ap.shown) { const c = h.indexOf(Math.min(...h)), n = 66 + s.wins.length * 36 + (s.more ? 32 : 0) + 8; at[s.key] = {x: c * (cw + gap), y: h[c], h: n}; h[c] += n + gap }
                return {at: at, tall: Math.max(0, ...h)}
            }
            readonly property real tall: place.tall
            Repeater {
                model: ap.shown.map(s => s.key).join("\n").split("\n").filter(k => k !== "")      // rebuilt only when the set of apps changes
                AppCard { required property string modelData; pg: ap; s: ap.byKey[modelData] || null; readonly property var at: grid.place.at[modelData] || ({x: 0, y: 0, h: 0})
                          x: at.x; y: at.y; width: grid.cw; height: at.h }
            }
        }
    }
    UiEmpty {
        visible: ap.d.loaded && ap.shown.length === 0
        anchors { horizontalCenter: parent.horizontalCenter; top: filt.bottom; topMargin: 90 }
        icon: ap.d.bad ? "circle-alert" : ap.q !== "" ? "search" : "app-window"
        text: ap.d.bad ? "Couldn't read the open windows" : ap.q !== "" ? "Nothing open matches “" + filt.text.trim() + "”" : "Nothing else is open"
        hint: ap.d.bad ? "KDE didn't answer. Open this page again to retry." : ap.q !== "" ? "" : "Open an app and it shows up here."
    }

    // ── menus ──
    function winMenu(id, item) { wM.wid = id; wM.at = item; wM.openAt(item) }
    function appMenu(key, item) { aM.key = key; aM.openAt(item) }
    UiMenu {
        id: wM
        property string wid: ""
        property var at: null
        property string next: ""                         // the corner picker opens after this menu is gone
        readonly property var w: (ap.winOf[wid] || {w: {}}).w
        width: 230
        items: [{text: "Go to it", icon: "arrow-right", action: "go"}, w.top ? {text: "Unstick", icon: "pin-off", action: "pin"} : {text: "Stick on top", icon: "pin", action: "pin"}, {text: "Stick in a corner", icon: "picture-in-picture-2", action: "corner"}]
            .concat(w.here === false ? [{text: "Bring to this desktop", icon: "monitor", action: "bring"}] : [])
            .concat([{text: w.min ? "Restore" : "Minimise", icon: w.min ? "expand" : "minus", action: "min"}, {text: "Close window", icon: "x", danger: true, action: "close"}])
        onTriggered: (k) => {
            if (k === "go") ap.go(wid); else if (k === "pin") ap.pin(wid, null); else if (k === "corner") next = k; else if (k === "bring") openapps.bring(wid)
            else if (k === "min") openapps.minimize(wid, !w.min); else openapps.close(wid)
        }
        onClosed: { const k = next; next = ""; if (k !== "") pop.openFor(wid, at) }
    }
    UiMenu {
        id: aM
        property string key: ""
        readonly property var a: ap.d.apps.find(x => x.key === key) || ({wins: []})
        width: 230
        items: (a.new ? [{text: "Open another window", icon: "copy-plus", action: "new"}] : [])
            .concat([{text: a.wins.length > 1 ? "Close all " + a.wins.length + " windows" : "Close", icon: "x", action: "close"}, {text: "Force quit", icon: "skull", danger: true, action: "kill"}])
        onTriggered: (k) => { if (k === "new") { openapps.newWindow(key); win.hideWin() } else if (k === "close" && a.wins.length < 2) openapps.closeApp(key); else { sure.key = key; sure.app = a; sure.kill = k === "kill"; sure.open = true } }
    }
    AppPlace { id: pop; pg: ap }
    ClientDialog {
        id: sure
        property string key: ""
        property var app: ({wins: []})
        property bool kill: false
        anchors.fill: parent; boxW: 420; icon: kill ? "skull" : "x"; hint: ""
        title: (kill ? "Force quit " : "Close all of ") + (app.name || "") + "?"; okText: kill ? "Force quit" : "Close " + app.wins.length + " windows"
        onAccepted: { open = false; if (kill) openapps.killApp(key); else openapps.closeApp(key) }
        Text { width: parent.width; wrapMode: Text.Wrap; color: t.ink2; font.pixelSize: t.fsBody; lineHeight: 1.3
               text: sure.kill ? "It stops at once" + (sure.app.wins.length > 1 ? ", all " + sure.app.wins.length + " windows" : "") + ". Anything not saved is lost. Use this when it is frozen." : "Each window can still ask you to save first." }
    }
}
