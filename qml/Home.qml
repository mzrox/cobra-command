// Home dashboard: customisable cards (Card*.qml) in 3 columns. Layout = config home_layout via brief.layout():
// {"cols": [[{id, h}...] x3], "hidden": [ids]}; h > 0 fixed height, 0 = fill. ✎ (bottom-right) or "edit home" → edit mode.
import QtQuick
import QtQuick.Controls.Basic

Item {
    id: home
    property var freq: []
    property var recent: []
    property var scenes: []
    property var _raw: ({})
    function _set(k, json) { if (_raw[k] === json) return; _raw[k] = json; home[k] = JSON.parse(json) }   // unchanged → no rebuild
    function reload() { _set("freq", search.frequent()); _set("recent", sys.recent()); _set("scenes", search.sceneItems()) }
    Component.onCompleted: { reload(); collect(); loadLayout(); if (shown) morning() }
    Connections { target: win; function onVisibleChanged() { if (win.visible) home.reload() } }

    readonly property bool shown: win.visible && win.view === "home" && !win.searching
    onShownChanged: if (shown) morning()
    function mmss(ms) { const s = Math.max(0, Math.round(ms / 1000)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }
    function hm(min) { return min >= 60 ? Math.floor(min / 60) + "h " + (min % 60) + "m" : min + "m" }
    function g(cp) { return String.fromCodePoint(cp) }
    readonly property var todays: win.taskList.filter(t => !t.done && (t.section === "overdue" || t.section === "today"))
    readonly property var upcoming: win.taskList.filter(t => !t.done && (t.section === "upcoming" || t.section === "someday"))

    // ── layout ────────────────────────────────────────────────────────────
    readonly property var titles: ({nowplaying: "Now playing", quick: "Quick", today: "Today", launch: "Launch", system: "System",
                                    focus: "Focus", recent: "Recent files", power: "Power", briefing: "Briefing", phone: "Phone"})
    readonly property var minH: ({nowplaying: 150, quick: 400, today: 130, launch: 120, system: 200, focus: 124, recent: 110,
                                  power: 62, briefing: 120, phone: 130})
    readonly property var defH: ({nowplaying: 196, quick: 0, today: 0, launch: 214, system: 250, focus: 132, recent: 0,
                                  power: 62, briefing: 140, phone: 150})
    readonly property int sp: 14
    readonly property int trayH: editing ? 58 : 0
    property var lay: ({cols: [[], [], []], hidden: []})
    property var slots: ({})
    property var rects: ({})
    property var colX: [0, 0, 0]
    property var colW: [0, 0, 0]
    property real contentH: 0
    property bool editing: false
    property string _saved: ""
    property Item dragged: null
    onLayChanged: Qt.callLater(relayout)
    onTrayHChanged: Qt.callLater(relayout)

    function collect() { const m = {}; for (const ch of canvas.children) if (ch.cid) m[ch.cid] = ch; slots = m }
    function loadLayout() { lay = JSON.parse(brief.layout()) }
    function clone(l) { return JSON.parse(JSON.stringify(l)) }
    function posOf(id, l) {                                   // [column, index, column length]
        for (let ci = 0; ci < 3; ci++) for (let i = 0; i < l.cols[ci].length; i++) if (l.cols[ci][i].id === id) return [ci, i, l.cols[ci].length]
        return [0, 0, 1]
    }
    function entry(l, id) { const p = posOf(id, l); return l.cols[p[0]][p[1]] }
    function isFill(id, l) { const e = entry(l, id); return !!e && e.id === id && !(e.h > 0) }

    function relayout() {
        const W = canvas.width, H = Math.max(200, fl.height - trayH)
        if (W <= 0) return
        const wts = [10, 11, 10], avail = W - 2 * sp
        const r = {}, cx = [], cw = []
        let x = 0, maxH = 0
        for (let ci = 0; ci < 3; ci++) {
            const w = avail * wts[ci] / 31, col = lay.cols[ci]
            let fixed = sp * Math.max(0, col.length - 1), nFill = 0
            for (const e of col) { if (e.h > 0) fixed += Math.max(e.h, minH[e.id]); else nFill++ }
            const share = nFill ? (H - fixed) / nFill : 0
            let y = 0
            for (const e of col) {
                const s = slots[e.id]
                if (!s) continue
                const h = Math.round(e.h > 0 ? Math.max(e.h, minH[e.id]) : Math.max(minH[e.id], share))
                r[e.id] = {x: x, y: y, w: w, h: h}
                if (s !== dragged) { s.x = x; s.y = y }
                s.width = w; s.height = h; s.visible = true
                y += h + sp
            }
            maxH = Math.max(maxH, y - sp)
            cx.push(x); cw.push(w)
            x += w + sp
        }
        for (const id of lay.hidden) if (slots[id]) slots[id].visible = false
        rects = r; colX = cx; colW = cw
        contentH = maxH > H + 0.5 ? maxH + trayH : H               // overflow: room to scroll past the edit tray
    }

    // edit actions (work on `lay`; Done saves it through brief)
    function startEdit() { if (editing) return; _saved = JSON.stringify(lay); editing = true; win.say("edit layout · drag ⠿ to move · done saves") }
    function finishEdit(save) {
        if (save) brief.saveLayout(JSON.stringify(lay)); else lay = JSON.parse(_saved)
        editing = false
        if (!save) return
        loadLayout(); win.say("✓  layout saved")
    }
    function move(id, dc, di) {
        const l = clone(lay), p = posOf(id, l)
        const e = l.cols[p[0]].splice(p[1], 1)[0]
        if (dc !== 0) {
            const nc = Math.max(0, Math.min(2, p[0] + dc))
            l.cols[nc].splice(Math.min(p[1], l.cols[nc].length), 0, e)
        } else {
            l.cols[p[0]].splice(Math.max(0, Math.min(l.cols[p[0]].length, p[1] + di)), 0, e)
        }
        lay = l
    }
    function hideCard(id) { const l = clone(lay), p = posOf(id, l); l.cols[p[0]].splice(p[1], 1); l.hidden.push(id); lay = l }
    function addCard(id) {
        const l = clone(lay)
        l.hidden = l.hidden.filter(h => h !== id)
        let best = 1                                           // the column with the most free room
        let bestFree = -1e9
        for (let ci = 0; ci < 3; ci++) {
            let used = 0
            for (const e of l.cols[ci]) used += (e.h > 0 ? e.h : minH[e.id]) + sp
            if (fl.height - used > bestFree) { bestFree = fl.height - used; best = ci }
        }
        l.cols[best].push({id: id, h: defH[id]})
        lay = l
    }
    function resize(id, d) {
        const l = clone(lay), e = entry(l, id)
        const cur = e.h > 0 ? e.h : (rects[id] ? rects[id].h : defH[id] || minH[id])
        e.h = Math.max(minH[id], Math.round((cur + d) / 2) * 2)
        lay = l
    }
    function toggleFill(id) {
        const l = clone(lay), e = entry(l, id)
        e.h = e.h > 0 ? 0 : Math.round(rects[id] ? rects[id].h : defH[id] || minH[id])
        lay = l
    }

    // drag & drop: the dragged card follows the pointer; the others make room live
    function dragStart(s) { dragged = s }
    function dragMove(s) {
        const cxp = s.x + s.width / 2, cyp = s.y + 22
        let ci = 0
        for (let k = 1; k < 3; k++) if (cxp >= colX[k] - sp / 2) ci = k
        let idx = 0
        for (const e of lay.cols[ci]) {
            if (e.id === s.cid) continue
            const r = rects[e.id]
            if (r && r.y + r.h / 2 < cyp) idx++
        }
        const p = posOf(s.cid, lay)
        if (p[0] === ci && p[1] === idx) return
        const l = clone(lay)
        const e = l.cols[p[0]].splice(p[1], 1)[0]
        l.cols[ci].splice(Math.min(idx, l.cols[ci].length), 0, e)
        lay = l
    }
    function dragEnd(s) { dragged = null; relayout() }

    // first open each morning: bring the briefing into view with a soft accent ring
    function morning() {
        if (editing || !slots.briefing || !brief.morningCheck()) return
        if (lay.hidden.indexOf("briefing") >= 0) return
        const r = rects.briefing
        if (r) fl.contentY = Math.max(0, Math.min(r.y - 4, fl.contentHeight - fl.height))
        sBrief.glow = true
        glowOff.restart()
    }
    Timer { id: glowOff; interval: 9000; onTriggered: sBrief.glow = false }

    Connections {
        target: brief
        function onLayoutChanged() { if (!home.editing) home.loadLayout() }
        function onEditRequested() { home.startEdit() }
    }

    Flickable {
        id: fl
        anchors.fill: parent
        contentWidth: width; contentHeight: home.contentH
        readonly property bool overflow: contentHeight > height + 1
        interactive: overflow && !home.editing
        clip: overflow
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        onWidthChanged: Qt.callLater(home.relayout)
        onHeightChanged: Qt.callLater(home.relayout)
        WheelHandler {                                          // scroll while editing (flicking is off so drags move cards)
            enabled: home.editing && fl.overflow
            onWheel: (e) => fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, fl.contentY - e.angleDelta.y))
        }

        Item {
            id: canvas
            width: fl.width; height: home.contentH

            Repeater {                                          // edit mode: empty columns are drop targets
                model: home.editing ? 3 : 0
                Rectangle {
                    required property int index
                    visible: home.lay.cols[index].length === 0
                    x: home.colX[index]; y: 0; width: home.colW[index]; height: fl.height - home.trayH
                    radius: 14; color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.03)
                    border.width: 1; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.25)
                    Text { anchors.centerIn: parent; text: "drop cards here"; color: c.faint; font.family: c.mono; font.pixelSize: 12 }
                }
            }

            HomeSlot { cid: "nowplaying"; home: home; title: home.titles[cid]; CardNowPlaying { anchors.fill: parent; home: home } }
            HomeSlot { cid: "quick"; home: home; title: home.titles[cid]; CardQuick { anchors.fill: parent; home: home } }
            HomeSlot { id: sBrief; cid: "briefing"; home: home; title: home.titles[cid]; CardBriefing { anchors.fill: parent; home: home } }
            HomeSlot { cid: "today"; home: home; title: home.titles[cid]; CardToday { anchors.fill: parent; home: home } }
            HomeSlot { cid: "launch"; home: home; title: home.titles[cid]; CardLaunch { anchors.fill: parent; home: home } }
            HomeSlot { cid: "system"; home: home; title: home.titles[cid]; CardSystem { anchors.fill: parent; home: home } }
            HomeSlot { cid: "focus"; home: home; title: home.titles[cid]; CardFocus { anchors.fill: parent; home: home } }
            HomeSlot { cid: "recent"; home: home; title: home.titles[cid]; CardRecent { anchors.fill: parent; home: home } }
            HomeSlot { cid: "power"; home: home; title: home.titles[cid]; CardPower { anchors.fill: parent; home: home } }
            HomeSlot { cid: "phone"; home: home; title: home.titles[cid]; CardPhone { anchors.fill: parent; home: home } }
        }
        ScrollBar.vertical: ThinBar {}
    }

    // ── edit tray: hidden cards · reset · cancel · done ───────────────────
    Rectangle {
        id: tray
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 44; radius: 14
        visible: opacity > 0
        opacity: home.editing ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        color: c.panel; border.width: 1; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35)
        Row {
            anchors { left: parent.left; leftMargin: 16; right: tbtns.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 8
            clip: true
            Text { text: "✎  EDIT LAYOUT"; color: c.cyan; font.family: c.mono; font.pixelSize: 11; font.letterSpacing: 2; anchors.verticalCenter: parent.verticalCenter }
            Item { width: 8; height: 1 }
            Text { visible: home.lay.hidden.length === 0; text: "every card is on the board"; color: c.faint; font.family: c.sans; font.pixelSize: 12
                   anchors.verticalCenter: parent.verticalCenter }
            Text { visible: home.lay.hidden.length > 0; text: "add:"; color: c.muted; font.family: c.sans; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
            Repeater {
                model: home.lay.hidden
                Rectangle {
                    required property string modelData
                    anchors.verticalCenter: parent.verticalCenter
                    width: al.implicitWidth + 22; height: 28; radius: 14
                    color: ama.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.24) : ama_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.14) : Qt.rgba(1, 1, 1, 0.03)
                    border.width: 1; border.color: ama_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : c.line
                    scale: ama.pressed ? 0.95 : 1
                    Behavior on color { ColorAnimation { duration: 70 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                    Text { id: al; anchors.centerIn: parent; text: "+ " + (home.titles[parent.modelData] || parent.modelData)
                           color: ama_hh.hovered ? c.cyan : c.soft; font.family: c.sans; font.pixelSize: 12 }
                    HoverHandler { id: ama_hh }
                    MouseArea { id: ama; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: home.addCard(parent.modelData) }
                }
            }
        }
        Row {
            id: tbtns
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6
            Btn { text: "Reset"; fontSize: 11; confirm: true; onClicked: home.lay = JSON.parse(brief.defaultLayout()) }
            Btn { text: "Cancel"; fontSize: 11; onClicked: home.finishEdit(false) }
            Btn { text: "Done"; fontSize: 11; active: true; onClicked: home.finishEdit(true) }
        }
    }

    // ✎ hint, in the margin under the board
    Rectangle {
        visible: !home.editing
        anchors { right: parent.right; top: parent.bottom; topMargin: 2 }
        width: et.implicitWidth + 14; height: 16; radius: 8
        color: ema_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.12) : "transparent"
        scale: ema.pressed ? 0.95 : 1
        Behavior on color { ColorAnimation { duration: 70 } }
        Behavior on scale { NumberAnimation { duration: 90 } }
        Text { id: et; anchors.centerIn: parent; text: "✎ edit layout"; color: ema_hh.hovered ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 10
               Behavior on color { ColorAnimation { duration: 70 } } }
        HoverHandler { id: ema_hh }
        MouseArea { id: ema; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: home.startEdit() }
    }
}
