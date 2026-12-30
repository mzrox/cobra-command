// COBRA Command — one window for everything.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

ApplicationWindow {
    id: win
    width: 1260; height: 780
    minimumWidth: 980; minimumHeight: 600
    visible: !startHidden
    title: "COBRA Command"
    flags: Qt.Window | Qt.FramelessWindowHint
    color: c.base

    // ── state ─────────────────────────────────────────────────────────────
    property string view: "home"
    readonly property var views: [["home", "HOME"], ["organize", "ORGANIZE"], ["clipboard", "CLIPBOARD"], ["system", "SYSTEM"], ["ai", "AI"], ["work", "WORK"], ["settings", "SETTINGS"], ["me", "ME"]]
    property string toast: ""
    property var results: []
    property int gen: 0
    property int sel: 0
    property string armedKey: ""
    property string outTitle: ""
    property string outText: ""
    readonly property bool searching: q.text.trim() !== "" || outText !== ""

    property var taskList: []
    property var remUp: []
    property var remPast: []
    property var noteList: []
    property var st: ({open: 0, today: 0, notes: 0, rems: 0})
    property var stats: ({})
    property var tog: ({})
    property var media: ({ok: false})
    property var audio: ({vol: 0, muted: false})
    property int bright: -1
    readonly property bool narrow: width < 1200              // header: drop "/ COMMAND", the date and "due today" so the tabs never overlap

    function say(t) { toast = t; toastTimer.restart() }
    // Only reassign what actually changed: unchanged data must not rebuild lists (scroll, hover, edits survive).
    property var _raw: ({})
    function _changed(k, json) { if (_raw[k] === json) return false; _raw[k] = json; return true }
    function refreshPim() {
        let j = pim.tasks(); if (_changed("tasks", j)) taskList = JSON.parse(j)
        j = pim.reminders(); if (_changed("rems", j)) { const r = JSON.parse(j); remUp = r.up; remPast = r.past }
        j = pim.notes(); if (_changed("notes", j)) noteList = JSON.parse(j)
        j = pim.stats(); if (_changed("st", j)) st = JSON.parse(j)
    }
    function poll() { sys.pollAsync() }                           // results arrive via sys.onPolled
    function showWin() {
        if (!visible) show()
        raise(); requestActivate()
        if (view === "ai") aiView.focusInput(); else { q.forceActiveFocus(); q.selectAll() }
        poll(); refreshPim()
    }
    function hideWin() {
        organizer.flush()
        q.text = ""; outText = ""; armedKey = ""
        hide()
    }
    function go(v) {
        if (v.startsWith("note:")) { view = "organize"; organizer.openNote(v.slice(5)); return }
        view = v
        q.text = ""; outText = ""
        search.setView(v)
        if (v === "ai") aiView.focusInput(); else q.forceActiveFocus()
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
        else if (res === "clear") { q.text = ""; q.forceActiveFocus() }
        else if (res.startsWith("fill:")) { q.text = res.slice(5); q.cursorPosition = q.text.length; q.forceActiveFocus() }
        else if (res === "wait") {}
        else if (q.text.trim() !== "") requery.restart()
    }

    Component.onCompleted: { refreshPim(); search.setView(view); if (visible) { poll(); q.forceActiveFocus() } }
    Timer { interval: 2000; running: win.visible; repeat: true; onTriggered: win.poll() }
    Timer { id: requery; interval: 250; onTriggered: win.gen = search.query(q.text) }

    Connections {
        target: shell
        function onToggleRequested() { if (win.visible && win.active) win.hideWin(); else win.showWin() }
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
            let keep = -1                                     // same query re-delivered: the item you moved to stays selected
            if (prevKey !== "") for (let i = 0; i < res.length; i++) if (res[i].key === prevKey) { keep = i; break }
            win.results = res
            if (keep >= 0) win.sel = keep
            else if (win.sel >= win.results.length) win.sel = 0
        }
        function onToast(t) { win.say(t) }
        function onOutput(title, text) { win.outTitle = title; win.outText = text }
        function onViewRequest(v) { win.go(v) }
        function onHideRequest() { win.hideWin() }
    }
    Connections {
        target: sys
        function onToast(t) { win.say(t) }
        function onPolled(json) {
            const d = JSON.parse(json)
            win.stats = d.stats; win.bright = d.bright
            // these rarely change: skip the reassignment (and every dependent rebind) when identical
            const a = JSON.stringify(d.audio), t = JSON.stringify(d.tog), m = JSON.stringify(d.media)
            if (win._changed("audio", a)) win.audio = d.audio
            if (win._changed("tog", t)) win.tog = d.tog
            if (win._changed("media", m)) win.media = d.media
        }
    }
    Connections { target: pim; function onChanged() { win.refreshPim() } }
    onActiveChanged: if (!active) organizer.flush()
    onViewChanged: search.setView(view)

    Shortcut { sequence: "Esc"; onActivated: {
        if (win.outText !== "") win.outText = ""
        else if (q.text !== "") q.text = ""
        else if (win.view === "organize" && organizer.noteOpen) organizer.closeNote()
        else win.hideWin()
    } }
    Shortcut { sequence: "Ctrl+K"; onActivated: { q.forceActiveFocus(); q.selectAll() } }
    Shortcut { sequence: "Ctrl+L"; onActivated: { q.forceActiveFocus(); q.selectAll() } }
    Shortcut { sequence: "Ctrl+1"; onActivated: win.go("home") }
    Shortcut { sequence: "Ctrl+2"; onActivated: win.go("organize") }
    Shortcut { sequence: "Ctrl+3"; onActivated: win.go("clipboard") }
    Shortcut { sequence: "Ctrl+4"; onActivated: win.go("system") }
    Shortcut { sequence: "Ctrl+5"; onActivated: win.go("ai") }
    Shortcut { sequence: "Ctrl+6"; onActivated: win.go("work") }
    Shortcut { sequence: "Ctrl+7"; onActivated: win.go("settings") }
    Shortcut { sequence: "Ctrl+8"; onActivated: win.go("me") }
    Shortcut { sequence: "Ctrl+N"; onActivated: { win.go("organize"); organizer.newNote() } }
    Shortcut { sequence: "Ctrl+Q"; onActivated: { organizer.flush(); Qt.quit() } }
    Shortcut { sequence: "Ctrl+Space"; onActivated: sys.mediaAsync("PlayPause") }

    // ── header ────────────────────────────────────────────────────────────
    Item {
        id: header
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 56
        MouseArea { anchors.fill: parent; onPressed: win.startSystemMove() }

        Row {
            anchors { left: parent.left; leftMargin: 24; verticalCenter: parent.verticalCenter }
            spacing: 10
            Text { text: "◢"; color: c.cyan; font.family: c.mono; font.pixelSize: 15; anchors.verticalCenter: parent.verticalCenter }
            Text { text: "COBRA"; color: c.ice; font.family: c.mono; font.pixelSize: 14; font.bold: true; font.letterSpacing: 3; anchors.verticalCenter: parent.verticalCenter }
            Text { text: "/ COMMAND"; visible: !win.narrow; color: c.muted; font.family: c.mono; font.pixelSize: 14; font.letterSpacing: 3; anchors.verticalCenter: parent.verticalCenter }
        }

        Row {                                                  // view switcher
            anchors.centerIn: parent
            spacing: 4
            Repeater {
                model: win.views
                Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool cur: win.view === modelData[0] && !win.searching
                    width: vt.implicitWidth + 28; height: 30; radius: 15
                    color: cur ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], vma.pressed ? 0.22 : 0.14) : vma.pressed ? Qt.rgba(1, 1, 1, 0.09) : vma_hh.hovered ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
                    border.width: 1; border.color: cur ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : "transparent"
                    scale: vma.pressed ? 0.96 : 1
                    Behavior on color { ColorAnimation { duration: 80 } }
                    Behavior on border.color { ColorAnimation { duration: 80 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                    Text { id: vt; anchors.centerIn: parent; text: parent.modelData[1]; color: parent.cur ? c.cyan : vma_hh.hovered ? c.soft : c.muted
                           font.family: c.mono; font.pixelSize: 11; font.letterSpacing: 2
                           Behavior on color { ColorAnimation { duration: 80 } } }
                    HoverHandler { id: vma_hh }
                    MouseArea { id: vma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.go(parent.modelData[0]) }
                    readonly property int badge: modelData[0] === "system" ? (care.updateCount || 0) : 0
                    Rectangle {                                       // pending updates on SYSTEM
                        visible: parent.badge > 0
                        anchors { right: parent.right; top: parent.top; rightMargin: -4; topMargin: -5 }
                        width: Math.max(16, bt.implicitWidth + 8); height: 16; radius: 8; color: c.amber
                        Text { id: bt; anchors.centerIn: parent; text: parent.parent.badge > 99 ? "99+" : parent.parent.badge
                               color: "#1a1200"; font.family: c.mono; font.pixelSize: 9; font.bold: true }
                    }
                    ToolTip.visible: vma_hh.hovered; ToolTip.delay: 600
                    ToolTip.text: "Ctrl+" + (index + 1) + (badge > 0 ? "  ·  " + badge + " updates waiting" : "")
                }
            }
        }

        Row {
            anchors { right: closeBtn.left; rightMargin: 18; verticalCenter: parent.verticalCenter }
            spacing: 18
            Row {
                spacing: 6; visible: win.st.today > 0 && !win.narrow
                Text { text: win.st.today; color: c.amber; font.family: c.mono; font.pixelSize: 13; font.bold: true }
                Text { text: "due today"; color: c.muted; font.family: c.sans; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
            }
            Text {
                id: clock
                color: c.soft; font.family: c.mono; font.pixelSize: 13
                readonly property string fmt: win.narrow ? "HH:mm" : "ddd dd MMM  HH:mm"
                text: Qt.formatDateTime(new Date(), fmt)
                onFmtChanged: text = Qt.formatDateTime(new Date(), fmt)
                Timer { interval: 5000; running: win.visible; repeat: true; triggeredOnStart: true
                        onTriggered: clock.text = Qt.formatDateTime(new Date(), clock.fmt) }
            }
        }
        Rectangle {
            id: closeBtn
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            width: 28; height: 28; radius: 14
            color: closeMa.pressed ? Qt.rgba(1, 0.3, 0.43, 0.28) : closeMa_hh.hovered ? Qt.rgba(1, 0.3, 0.43, 0.15) : "transparent"
            scale: closeMa.pressed ? 0.92 : 1
            Behavior on color { ColorAnimation { duration: 70 } }
            Behavior on scale { NumberAnimation { duration: 90 } }
            Text { anchors.centerIn: parent; text: "✕"; color: closeMa_hh.hovered ? c.red : c.muted; font.pixelSize: 12
                   Behavior on color { ColorAnimation { duration: 70 } } }
            HoverHandler { id: closeMa_hh }
            MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.hideWin() }
            ToolTip.visible: closeMa_hh.hovered; ToolTip.delay: 700; ToolTip.text: "Hide (Esc)"
        }
    }

    // ── the master bar ────────────────────────────────────────────────────
    Rectangle {
        id: bar
        anchors { left: parent.left; right: parent.right; top: header.bottom; leftMargin: 20; rightMargin: 20 }
        height: 54; radius: 27
        color: c.panel
        border.width: 1
        border.color: q.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.7) : c.line
        Behavior on border.color { ColorAnimation { duration: 160 } }

        Text {
            id: chev
            anchors { left: parent.left; leftMargin: 22; verticalCenter: parent.verticalCenter }
            text: "❯"; color: c.cyan; font.family: c.mono; font.pixelSize: 17
        }
        TextField {
            id: q
            objectName: "q"
            anchors { left: chev.right; leftMargin: 12; right: hint.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            background: null
            color: c.ice
            font.family: c.mono; font.pixelSize: 16
            placeholderText: win.view === "organize" ? "add a task…   r 10m tea   ·   n Project ideas   ·   or search anything"
                                                     : "search anything…   @ ask AI   do …   w windows   p projects   help"
            placeholderTextColor: c.faint
            selectionColor: c.cyan; selectedTextColor: "#03141a"
            onTextChanged: { win.sel = 0; win.armedKey = ""; if (text.trim() === "") win.results = []; else win.gen = search.query(text) }
            Keys.onDownPressed: if (win.results.length) win.sel = (win.sel + 1) % win.results.length
            Keys.onUpPressed: if (win.results.length) win.sel = (win.sel - 1 + win.results.length) % win.results.length
            Keys.onTabPressed: {
                const it = win.results[win.sel]
                if (it && it.complete) { text = it.complete; cursorPosition = text.length }
                else if (win.results.length) win.sel = (win.sel + 1) % win.results.length
            }
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_PageDown) { win.sel = Math.min(win.results.length - 1, win.sel + 8); e.accepted = true }
                else if (e.key === Qt.Key_PageUp) { win.sel = Math.max(0, win.sel - 8); e.accepted = true }
                else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) {
                    win.runSel((e.modifiers & Qt.ControlModifier) ? "ctrl" : (e.modifiers & Qt.ShiftModifier) ? "alt" : ""); e.accepted = true
                } else if (e.key === Qt.Key_C && (e.modifiers & Qt.ControlModifier) && selectedText === "" && win.outText !== "") {
                    sys.copy(win.outText); win.say("⧉  copied output"); e.accepted = true
                } else if (e.key === Qt.Key_C && (e.modifiers & Qt.ControlModifier) && selectedText === "" && win.results[win.sel]) {
                    const it = win.results[win.sel]
                    sys.copy(it.action.path || it.action.text || it.action.url || it.title); win.say("⧉  copied"); e.accepted = true
                }
            }
        }
        Text {
            id: hint
            anchors { right: parent.right; rightMargin: 22; verticalCenter: parent.verticalCenter }
            text: win.toast !== "" ? win.toast : win.searching ? "↵ open  ⇧↵ more  ⌃↵ alt  esc" : "type help · Ctrl 1-8 views · Esc hide"
            color: win.toast.startsWith("!") ? c.red : win.toast !== "" ? c.cyan : c.faint
            font.family: c.mono; font.pixelSize: 12
            elide: Text.ElideRight
            width: Math.min(implicitWidth, 420)
            Timer { id: toastTimer; interval: 2800; onTriggered: win.toast = "" }
        }
    }

    // ── content ───────────────────────────────────────────────────────────
    Item {
        id: content
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom; margins: 20; topMargin: 16 }

        StackLayout {
            anchors.fill: parent
            visible: !win.searching
            currentIndex: ["home", "organize", "clipboard", "system", "ai", "work", "settings", "me"].indexOf(win.view)
            Home { }
            Organizer { id: organizer }
            ClipboardView { active: win.view === "clipboard" && win.visible && !win.searching }
            SystemView { active: win.view === "system" && win.visible && !win.searching }
            AIView { id: aiView; active: win.view === "ai" && win.visible && !win.searching }
            WorkView { active: win.view === "work" && win.visible && !win.searching }
            SettingsView { active: win.view === "settings" && win.visible && !win.searching }
            MeView { active: win.view === "me" && win.visible && !win.searching }
        }
        Results {
            anchors.fill: parent
            visible: win.searching
        }
        VoiceOverlay {                                         // dictation pill on every tab (the AI tab has its own)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 24
            visible: win.view !== "ai" && opacity > 0
        }
    }
}
