// COBRA Command v2 "Signal" — shell: floating sidebar + content plane + command palette. See DESIGN.md.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

ApplicationWindow {
    id: win
    width: 1280; height: 800
    minimumWidth: 1000; minimumHeight: 620
    visible: !startHidden
    title: "COBRA Command"
    flags: Qt.Window | Qt.FramelessWindowHint
    color: t.glass ? Qt.alpha(t.bg, 0.88) : t.bg
    font.family: t.sans

    // ── navigation ────────────────────────────────────────────────────────
    // keys stay the same as v1 (backends emit viewRequest with these); labels are new.
    readonly property var nav: [
        {key: "home", label: "Home", icon: "house", sc: 1},
        {key: "clients", label: "Clients", icon: "users", sc: 9},
        {key: "payments", label: "Payments", icon: "wallet", sc: "M"},
        {key: "apps", label: "Apps", icon: "app-window", sc: 0},
        {key: "organize", label: "Planner", icon: "list-checks", sc: 2},
        {key: "clipboard", label: "Clipboard", icon: "clipboard", sc: 3},
        {key: "convert", label: "Convert", icon: "replace", sc: "E"},
        {key: "system", label: "System", icon: "activity", sc: 4},
        {key: "ai", label: "Assistant", icon: "sparkles", sc: 5},
        {key: "work", label: "Work", icon: "briefcase", sc: 6},
        {key: "me", label: "Me", icon: "user-round", sc: 8}
    ]
    property string view: "home"
    property bool railCollapsed: false
    property var backPage: null                           // a page that uses Esc to step back: has `active` and back() → true when it did

    // ── shared state pages read (same names as v1 so pages stay simple) ──
    property var stats: ({})
    property var tog: ({})
    property var media: ({ok: false})
    property var audio: ({vol: 0, muted: false})
    property int bright: -1
    property var taskList: []
    property var remUp: []
    property var remPast: []
    property var noteList: []
    property var st: ({open: 0, today: 0, notes: 0, rems: 0})

    // ── command palette state ─────────────────────────────────────────────
    property bool searching: palette.open
    property var results: []
    property int gen: 0
    property int sel: 0
    property string armedKey: ""
    property string outTitle: ""
    property string outText: ""

    signal flushRequested()                               // pages with unsaved edits save now (window hiding)
    signal focusRequested(string view)                    // a page should focus its main input

    function say(s) { toast.show(s) }
    property var _raw: ({})
    function _changed(k, json) { if (_raw[k] === json) return false; _raw[k] = json; return true }
    function refreshPim() {
        let j = pim.tasks(); if (_changed("tasks", j)) taskList = JSON.parse(j)
        j = pim.reminders(); if (_changed("rems", j)) { const r = JSON.parse(j); remUp = r.up; remPast = r.past }
        j = pim.notes(); if (_changed("notes", j)) noteList = JSON.parse(j)
        j = pim.stats(); if (_changed("st", j)) st = JSON.parse(j)
    }
    function poll() { sys.pollAsync() }
    function go(v) {
        if (v.startsWith("note:")) { view = "organize"; focusRequested("note:" + v.slice(5)); return }
        if (v === "calls:open") { palette.close(); view = "organize"; search.setView("organize"); focusRequested("calls"); return }
        palette.close()
        view = v
        search.setView(v)
        focusRequested(v)
    }
    function openPalette(text) { palette.show(text || "") }
    function showWin() {
        if (!visible) show()
        raise(); requestActivate()
        poll(); refreshPim(); search.warm()
    }
    function hideWin() {
        flushRequested()
        palette.close()
        hide()
    }
    function runSel(mode) {
        const it = results[sel]
        if (!it) return
        mode = mode === true ? "alt" : (!mode ? "" : mode)
        const act = mode !== "" && it[mode] ? it[mode] : null
        if (mode !== "" && !act) return
        const needs = mode === "" ? it.confirm : (act.confirm || (mode === "alt" && it.confirm))
        if (needs && armedKey !== it.key + mode) {
            armedKey = it.key + mode
            say("press again to confirm: " + (act ? act.label : it.title))
            return
        }
        armedKey = ""
        const res = search.runMode(JSON.stringify(it), mode)
        if (res === "hide") hideWin()
        else if (res === "clear") palette.setText("")
        else if (res.startsWith("fill:")) palette.setText(res.slice(5))
        else if (res === "wait") {}
        else if (palette.text.trim() !== "") requery.restart()
    }

    Component.onCompleted: { refreshPim(); search.setView(view); if (visible) poll() }
    Timer { interval: 2000; running: win.visible; repeat: true; onTriggered: win.poll() }
    Timer { id: requery; interval: 250; onTriggered: win.gen = search.query(palette.text) }

    Connections {
        target: shell
        function onToggleRequested() { if (win.visible && win.active) win.hideWin(); else { win.showWin(); palette.show("") } }
        function onShowRequested() { win.showWin() }
    }
    Connections {
        target: search
        function onResults(g, json) {
            if (g < win.gen) return
            const same = g === win.gen
            const prevKey = same && win.sel > 0 && win.results[win.sel] ? win.results[win.sel].key : ""
            win.gen = g
            const res = JSON.parse(json)
            let keep = -1
            if (prevKey !== "") for (let i = 0; i < res.length; i++) if (res[i].key === prevKey) { keep = i; break }
            win.results = res
            if (keep >= 0) win.sel = keep
            else if (win.sel >= win.results.length) win.sel = 0
        }
        function onToast(s) { win.say(s) }
        function onOutput(title, text) { win.outTitle = title; win.outText = text; if (!palette.open) palette.show("") }
        function onViewRequest(v) { win.go(v) }
        function onHideRequest() { win.hideWin() }
    }
    Connections {
        target: sys
        function onToast(s) { win.say(s) }
        function onPolled(json) {
            const d = JSON.parse(json)
            win.stats = d.stats; win.bright = d.bright
            const a = JSON.stringify(d.audio), g = JSON.stringify(d.tog), m = JSON.stringify(d.media)
            if (win._changed("audio", a)) win.audio = d.audio
            if (win._changed("tog", g)) win.tog = d.tog
            if (win._changed("media", m)) win.media = d.media
        }
    }
    Connections { target: pim; function onChanged() { win.refreshPim() } }
    onActiveChanged: if (!active) flushRequested()
    onViewChanged: search.setView(view)

    // ── keyboard ──────────────────────────────────────────────────────────
    Shortcut { sequence: "Esc"; onActivated: { if (palette.open) palette.back(); else if (!(win.backPage && win.backPage.active && win.backPage.back())) win.hideWin() } }
    Shortcut { sequences: ["Ctrl+K", "Ctrl+L", "Ctrl+Space"]; onActivated: palette.show("") }
    Shortcut { sequence: "Ctrl+Q"; onActivated: { win.flushRequested(); Qt.quit() } }
    Shortcut { sequence: "Ctrl+\\"; onActivated: win.railCollapsed = !win.railCollapsed }
    Repeater {
        model: [["1", "home"], ["2", "organize"], ["3", "clipboard"], ["4", "system"], ["5", "ai"], ["6", "work"], ["7", "settings"], ["8", "me"], ["9", "clients"], ["0", "apps"], ["E", "convert"], ["M", "payments"]]
        Item { required property var modelData; Shortcut { sequence: "Ctrl+" + modelData[0]; onActivated: win.go(modelData[1]) } }
    }

    // ── layout: rail + content, floating with gaps ───────────────────────
    Sidebar {
        id: rail
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: t.gap }
        width: win.railCollapsed ? 64 : 236
        Behavior on width { enabled: !cfg.reduceMotion; NumberAnimation { duration: t.med; easing.type: Easing.OutQuart } }
    }

    UiPlane {
        id: content
        anchors { left: rail.right; leftMargin: t.gap; right: parent.right; top: parent.top; bottom: parent.bottom; margins: t.gap }
        clip: true
        UiBackdrop {}

        // lazy pages: each is created the first time it's visited, then kept (state survives tab switches)
        Repeater {
            model: [["home", "PageHome.qml"], ["organize", "PagePlanner.qml"], ["clipboard", "PageClipboard.qml"], ["system", "PageSystem.qml"],
                    ["ai", "PageAssistant.qml"], ["work", "PageWork.qml"], ["clients", "PageClients.qml"], ["payments", "PagePayments.qml"], ["apps", "PageApps.qml"], ["convert", "PageConvert.qml"], ["me", "PageMe.qml"], ["settings", "PageSettings.qml"]]
            Loader {
                required property var modelData
                property bool visited: false
                readonly property bool current: win.view === modelData[0]
                anchors.fill: parent
                visible: current
                active: visited || current
                onCurrentChanged: if (current) visited = true
                source: modelData[1]
                onLoaded: if (item && item.hasOwnProperty("active")) item.active = Qt.binding(() => current && win.visible && !win.searching)
            }
        }
    }

    CommandPalette { id: palette; anchors.fill: parent }

    UiToast { id: toast; z: 50; anchors { horizontalCenter: content.horizontalCenter; bottom: parent.bottom; bottomMargin: 26 } }
    VoiceOverlay { z: 40; anchors { horizontalCenter: content.horizontalCenter; bottom: parent.bottom; bottomMargin: 74 } }
    CallPill { z: 40; anchors { right: content.right; rightMargin: 22; top: parent.top; topMargin: 22 } }
}
