// Planner › Tasks: natural-language add field, grouped list (overdue · today · upcoming · someday · done today) with a
// crisp check, priority marker, due chip, inline rename (double-click / Enter), hover actions; reminders timeline on the right.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "PlannerSync.js" as S

Item {
    id: tk
    property var page: null
    property bool active: false

    function focusMain() { add.focusInput() }
    function newItem() { add.focusInput() }

    // ── data ──
    ListModel { id: taskModel }
    property var counts: ({})
    function sync() {
        const c = {}
        for (const x of win.taskList) c[x.section] = (c[x.section] || 0) + 1
        counts = c
        S.sync(taskModel, win.taskList.map(x => ({tid: x.id, title: x.title, done: !!x.done, prio: x.prio || "", project: x.project || "",
                                                   section: x.section || "", when: x.when || ""})), "tid")
    }
    onActiveChanged: if (active) sync()
    Component.onCompleted: sync()
    Connections { target: win; enabled: tk.active; function onTaskListChanged() { tk.sync() } }

    readonly property var secName: ({overdue: "Overdue", today: "Today", upcoming: "Upcoming", someday: "Someday", done: "Done today"})
    readonly property var secIcon: ({overdue: "triangle-alert", today: "sun", upcoming: "calendar-days", someday: "inbox", done: "check-check"})

    // ── natural-language preview (mirrors hud-pim's parser closely enough for a hint) ──
    readonly property var days: ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    function isDay(w) {
        const x = w.toLowerCase()
        if (["today", "tonight", "tomorrow", "tmr", "tom"].includes(x)) return true
        if (days.includes(x.slice(0, 3)) && (x.length <= 3 || ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"].includes(x))) return true
        return /^\d{4}-\d\d-\d\d$/.test(x) || /^\d{1,2}[\/.]\d{1,2}$/.test(x)
    }
    function isClock(w) { const m = /^(\d{1,2})(?::(\d{2}))?\s*(am|pm)?$/i.exec(w); return !!m && (m[2] !== undefined || m[3] !== undefined) }
    function parse(s) {
        s = s.trim()
        if (s === "") return null
        const m = /^(t|task|r|remind|n|note):?\s+(.+)$/i.exec(s)
        const kind = m ? ({t: "task", r: "reminder", n: "note"})[m[1][0].toLowerCase()] : "task"
        const rest = m ? m[2] : s
        if (kind === "note") return {kind: kind, prefixed: !!m, due: "", prio: "", proj: ""}
        let w = rest.split(/\s+/)
        let prio = "", proj = ""
        if (kind === "task") {
            if (w.includes("!high") || w.includes("!")) prio = "high"; else if (w.includes("!low")) prio = "low"
            const p = w.find(x => x.startsWith("+") && x.length > 1); if (p) proj = p.slice(1)
            w = w.filter(x => !["!high", "!low", "!"].includes(x) && !(x.startsWith("+") && x.length > 1))
        }
        const due = []
        if (kind === "reminder") {                          // relative: 10m · 2h · 1h30m · in 10 min
            for (const k of [3, 2, 1]) {
                const head = w.slice(0, k).join(" ").toLowerCase()
                if (w.length >= k && /^(?:in\s+)?(?:\d+\s*(?:d|h|m|s|min|mins|hr|hrs|hours?|minutes?|days?)\s*)+$/.test(head)) { due.push(w.slice(0, k).join(" ")); w = w.slice(k); break }
            }
        }
        if (due.length === 0) {
            for (let i = 0; i < 3 && w.length; i++) {
                if (["at", "on", "by"].includes(w[0].toLowerCase())) { w.shift(); continue }
                if (isDay(w[0]) || isClock(w[0])) { due.push(w.shift()); continue }
                break
            }
            if (due.length === 0)
                for (let i = 0; i < 3 && w.length; i++) {
                    const x = w[w.length - 1]
                    if (isDay(x) || isClock(x)) { due.unshift(w.pop()); continue }
                    if (["at", "on", "by"].includes(x.toLowerCase()) && due.length) { w.pop(); continue }
                    break
                }
        }
        return {kind: kind, prefixed: !!m, due: due.join(" "), prio: prio, proj: proj}
    }
    readonly property var preview: parse(add.text)
    function submit() {
        const s = add.text.trim()
        if (s === "") return
        const p = parse(s)
        const r = pim.capture(p && p.prefixed ? s : "t " + s)
        if (r.startsWith("note:")) { tk.page.openNote(r.slice(5)) }
        else if (r) win.say(r)
        if (!r.startsWith("!")) add.text = ""
    }

    // ── priority menu (shared) ──
    property string menuFor: ""
    UiMenu {
        id: prioMenu
        width: 190
        items: [{text: "High priority", icon: "signal-high", action: "high"}, {text: "No priority", icon: "signal-medium", action: "none"},
                {text: "Low priority", icon: "signal-low", action: "low"}]
        onTriggered: (k) => { pim.setTaskPrio(tk.menuFor, k === "none" ? "" : k) }
        onClosed: tk.menuFor = ""
    }

    RowLayout {
        anchors.fill: parent
        spacing: 28

        // ════ tasks ════
        Item {
            Layout.fillWidth: true; Layout.fillHeight: true

            UiInput {
                id: add
                width: parent.width; h: 40; icon: "plus"
                placeholder: "Add a task, a reminder (r …) or a note (n …)"
                onAccepted: tk.submit()
                Keys.onDownPressed: { if (taskModel.count) { lv.currentIndex = Math.max(0, lv.currentIndex); lv.forceActiveFocus() } }
            }
            Item {                                         // parse preview / hint (fixed height: nothing below moves)
                id: hint
                anchors { left: parent.left; right: parent.right; top: add.bottom; topMargin: 8 }
                height: 22
                Text {
                    visible: !tk.preview
                    anchors { left: parent.left; leftMargin: 2; verticalCenter: parent.verticalCenter; right: parent.right }
                    elide: Text.ElideRight
                    text: "Try “invoice fri 5pm !high +acme”  ·  “r 10m tea”  ·  “n idea”"
                    color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall
                }
                Row {
                    visible: !!tk.preview
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    UiBadge { text: tk.preview ? ({task: "Task", reminder: "Reminder", note: "Note"})[tk.preview.kind] : ""
                              icon: tk.preview ? ({task: "list-checks", reminder: "bell", note: "notebook-pen"})[tk.preview.kind] : "" }
                    UiBadge { visible: !!tk.preview && tk.preview.due !== ""; icon: "calendar"; text: tk.preview ? tk.preview.due : "" }
                    UiBadge { visible: !!tk.preview && tk.preview.kind === "reminder" && tk.preview.due === ""; icon: "circle-alert"; tone: "warning"; text: "needs a time — r 5pm …" }
                    UiBadge { visible: !!tk.preview && tk.preview.prio !== ""; icon: tk.preview && tk.preview.prio === "low" ? "signal-low" : "signal-high"
                              tone: tk.preview && tk.preview.prio === "high" ? "danger" : "neutral"; text: tk.preview && tk.preview.prio === "high" ? "High" : "Low" }
                    UiBadge { visible: !!tk.preview && tk.preview.proj !== ""; icon: "folder"; text: tk.preview ? "+" + tk.preview.proj : "" }
                }
                Row {
                    visible: !!tk.preview
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    UiKbd { keys: "↵"; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "to add"; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                }
            }

            ListView {
                id: lv
                anchors { left: parent.left; right: parent.right; top: hint.bottom; topMargin: 6; bottom: parent.bottom }
                clip: true
                model: taskModel
                spacing: 1
                currentIndex: -1
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                keyNavigationEnabled: true
                highlightMoveDuration: 0
                C.ScrollBar.vertical: UiScrollBar {}
                moveDisplaced: Transition { enabled: !cfg.reduceMotion; NumberAnimation { properties: "y"; duration: t.med; easing.type: Easing.OutQuart } }
                section.property: "section"
                section.delegate: Item {
                    required property string section
                    width: ListView.view.width; height: 40
                    Row {
                        id: sh
                        anchors { left: parent.left; leftMargin: 10; bottom: parent.bottom; bottomMargin: 8 }
                        spacing: 8
                        UiIcon { name: tk.secIcon[section] || "circle"; size: 14; color: section === "overdue" ? t.warning : t.ink3; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: tk.secName[section] || section; color: section === "overdue" ? t.warning : t.ink2
                               font.family: t.sans; font.pixelSize: t.fsBody; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: String(tk.counts[section] || 0); color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall
                               font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Rectangle { anchors { left: sh.right; leftMargin: 12; right: parent.right; rightMargin: 10; verticalCenter: sh.verticalCenter }
                                height: 1; color: t.line }
                }
                Keys.onPressed: (e) => {
                    const it = lv.currentItem
                    if (!it) return
                    if (e.key === Qt.Key_Space) { it.check(); e.accepted = true }
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_F2) { it.startEdit(); e.accepted = true }
                    else if (e.key === Qt.Key_Delete) { pim.deleteTask(it.tid); win.say("Task deleted"); e.accepted = true }
                    else if (e.key === Qt.Key_P) { pim.setTaskPrio(it.tid, it.prio === "" ? "high" : it.prio === "high" ? "low" : ""); e.accepted = true }
                    else if (e.key === Qt.Key_Up && lv.currentIndex === 0) { add.focusInput(); e.accepted = true }
                }

                delegate: Rectangle {
                    id: row
                    required property int index
                    required property string tid
                    required property string title
                    required property bool done
                    required property string prio
                    required property string project
                    required property string section
                    required property string when
                    readonly property bool sel: lv.activeFocus && ListView.isCurrentItem
                    property bool editing: false
                    function check() { ck.activate() }
                    function startEdit() { ed.text = row.title; editing = true; ed.forceActiveFocus(); ed.selectAll() }
                    function commit() {
                        if (!editing) return
                        editing = false
                        const v = ed.text.trim()
                        if (v !== "" && v !== row.title) pim.renameTask(row.tid, v)
                        lv.forceActiveFocus()
                    }
                    function cancel() { editing = false; lv.forceActiveFocus() }

                    width: lv.width - 10; height: 40; radius: t.r2
                    color: row.sel ? Qt.alpha(t.accent, .12) : row.editing ? Qt.alpha(t.ink, .06) : rh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                    Behavior on color { ColorAnimation { duration: t.fast } }
                    HoverHandler { id: rh }
                    MouseArea {
                        anchors.fill: parent; z: -1
                        onClicked: { lv.currentIndex = row.index; lv.forceActiveFocus() }
                        onDoubleClicked: { lv.currentIndex = row.index; row.startEdit() }
                    }
                    Rectangle { visible: row.sel; width: 4; height: 4; radius: 2; color: t.accent; x: 3; anchors.verticalCenter: parent.verticalCenter }

                    PlannerCheck {
                        id: ck
                        x: 12; anchors.verticalCenter: parent.verticalCenter
                        checked: row.done; warn: row.section === "overdue"
                        tip: row.done ? "Mark as not done" : "Complete"
                        onToggled: pim.toggleTask(row.tid)
                    }
                    Item {                                 // priority marker: 3-bar signal
                        id: pm
                        anchors { left: ck.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        width: 11; height: 10
                        opacity: row.prio === "" ? 0 : (row.done ? 0.5 : 1)
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                x: index * 4; width: 2.5; radius: 1
                                height: 4 + index * 3; y: pm.height - height
                                color: row.prio === "high" ? t.danger : index === 0 ? t.ink2 : Qt.alpha(t.ink, .14)
                            }
                        }
                        UiTooltip { target: pm; text: row.prio === "high" ? "High priority" : "Low priority"; shown: pmh.hovered && row.prio !== "" }
                        HoverHandler { id: pmh }
                    }
                    Text {
                        id: ttl
                        visible: !row.editing
                        anchors { left: pm.right; leftMargin: 10; right: trail.roomy ? trail.left : parent.right; rightMargin: trail.roomy ? 12 : Math.max(trail.width, acts.width) + 18; verticalCenter: parent.verticalCenter }
                        text: row.title; textFormat: Text.PlainText; elide: Text.ElideRight
                        color: row.done ? t.ink4 : t.ink; font.strikeout: row.done
                        font.family: t.sans; font.pixelSize: t.fsBody + 1
                    }
                    TextInput {
                        id: ed
                        visible: row.editing
                        anchors.fill: ttl
                        verticalAlignment: TextInput.AlignVCenter
                        color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody + 1
                        selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                        selectByMouse: true; clip: true
                        Keys.onReturnPressed: row.commit()
                        Keys.onEnterPressed: row.commit()
                        Keys.onEscapePressed: row.cancel()
                        Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && row.editing) e.accepted = true }
                        onActiveFocusChanged: if (!activeFocus && row.editing) row.commit()
                    }
                    Rectangle {                            // inline-edit underline (signal line)
                        visible: row.editing
                        anchors { left: ttl.left; right: ttl.right; bottom: parent.bottom; bottomMargin: 7 }
                        height: 1; color: Qt.alpha(t.accent, .6)
                    }
                    Row {
                        id: trail
                        readonly property bool roomy: lv.width >= 560          // wide: actions get their own slot; narrow: they replace the chips on hover
                        anchors { right: parent.right; rightMargin: roomy ? acts.width + 14 : 8; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        opacity: roomy || !acts.shown ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: t.fast } }
                        UiBadge { visible: row.project !== ""; text: "+" + row.project; anchors.verticalCenter: parent.verticalCenter }
                        UiBadge {
                            visible: row.when !== "" && !row.done
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.when
                            icon: row.section === "overdue" ? "clock" : row.section === "today" ? "sun" : "calendar"
                            tone: row.section === "overdue" ? "warning" : "neutral"
                        }
                    }
                    Row {
                        id: acts
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        readonly property bool shown: rh.hovered || row.sel || tk.menuFor === row.tid
                        opacity: shown ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: t.fast } }
                        UiIconButton { id: fb; icon: "flag"; box: 26; iconSize: 14; tip: "Priority"; enabled: acts.opacity > 0
                                       onClicked: { tk.menuFor = row.tid; prioMenu.openAt(fb) } }
                        UiIconButton { id: db; icon: "trash-2"; box: 26; iconSize: 14; tip: "Delete"; enabled: acts.opacity > 0
                                       tint: hovered ? t.danger : t.ink2
                                       onClicked: { pim.deleteTask(row.tid); win.say("Task deleted") } }
                    }
                }

                UiEmpty {
                    visible: lv.count === 0
                    anchors.centerIn: parent
                    icon: "check-check"; text: "Nothing to do"
                    hint: "Type a task above — dates, !high and +project are understood. Start with r for a reminder or n for a note."
                }
            }
        }

        // ════ reminders timeline ════
        Rectangle {
            id: remPanel
            Layout.preferredWidth: Math.max(224, Math.min(330, tk.width * 0.32)); Layout.fillHeight: true
            radius: t.r3; color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
            UiBrackets { inset: 6; tone: win.remUp.length ? Qt.alpha(t.accent, .55) : Qt.alpha(t.ink, .18) }

            UiSection {
                id: rsec
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 18; rightMargin: 14; topMargin: 12 }
                title: "Reminders"; count: win.remUp.length ? String(win.remUp.length) : ""
                Text { visible: remPanel.width >= 270; text: "r 10m tea"; color: t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter }
            }

            Flickable {
                id: rf
                anchors { left: parent.left; right: parent.right; top: rsec.bottom; bottom: parent.bottom; topMargin: 8; bottomMargin: 12 }
                clip: true
                contentHeight: rcol.height
                boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: UiScrollBar {}
                Column {
                    id: rcol
                    width: rf.width
                    Repeater {
                        model: win.remUp
                        Item {
                            id: ri
                            required property var modelData
                            required property int index
                            readonly property bool next: index === 0
                            readonly property var parts: (modelData.when || "").split(" ")
                            readonly property int rail: remPanel.width < 270 ? 80 : 89
                            width: rcol.width; height: 58
                            HoverHandler { id: rih }
                            Rectangle { anchors { fill: parent; leftMargin: 8; rightMargin: 8 } radius: t.r2
                                        color: rih.hovered ? Qt.alpha(t.ink, .04) : "transparent"
                                        Behavior on color { ColorAnimation { duration: t.fast } } }
                            Column {                       // time readout
                                id: tcol
                                x: 16; width: ri.rail - 22; anchors.top: parent.top; anchors.topMargin: 11
                                spacing: 2
                                Text { text: ri.parts.length > 1 ? ri.parts[ri.parts.length - 1] : ""; color: ri.next ? t.ink : t.ink2
                                       font.family: t.mono; font.pixelSize: t.fsBody + 1; font.features: { "tnum": 1 } }
                                Text { text: ri.parts.slice(0, -1).join(" "); color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                                       width: parent.width; elide: Text.ElideRight }
                            }
                            Rectangle {                    // rail
                                x: ri.rail; width: 1; color: t.line
                                y: ri.index === 0 ? 20 : 0
                                height: ri.index === win.remUp.length - 1 && win.remPast.length === 0 ? 20 - y : parent.height - y
                            }
                            Item {                         // node
                                x: ri.rail - 5; y: 15; width: 11; height: 11
                                Rectangle { anchors.centerIn: parent; width: 17; height: 17; radius: 8.5; visible: ri.next; color: Qt.alpha(t.accent, .22) }
                                Rectangle { anchors.centerIn: parent; width: ri.next ? 8 : 7; height: width; radius: width / 2
                                            color: ri.next ? t.accent : t.surface; border.width: ri.next ? 0 : 1.5; border.color: t.ink4 }
                            }
                            Column {
                                anchors { left: parent.left; leftMargin: ri.rail + 16; right: parent.right; rightMargin: 16; top: parent.top; topMargin: 10 }
                                spacing: 3
                                Text { width: parent.width; text: ri.modelData.title; textFormat: Text.PlainText; elide: Text.ElideRight
                                       color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody; font.weight: Font.Medium }
                                Text { text: ri.modelData.left || ""; color: ri.next ? t.accent : t.ink3
                                       font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                            }
                            UiIconButton { id: rdel; anchors { right: parent.right; rightMargin: 12; top: parent.top; topMargin: 29 }
                                           icon: "x"; box: 24; iconSize: 14; tip: "Delete reminder"
                                           opacity: rih.hovered ? 1 : 0; enabled: opacity > 0; tint: hovered ? t.danger : t.ink3
                                           Behavior on opacity { NumberAnimation { duration: t.fast } }
                                           onClicked: { pim.deleteReminder(ri.modelData.id); win.say("Reminder deleted") } }
                        }
                    }
                    Item {
                        visible: win.remPast.length > 0
                        width: rcol.width; height: 34
                        Text { x: 18; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; text: "Earlier"; color: t.ink3
                               font.family: t.sans; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
                    }
                    Repeater {
                        model: win.remPast
                        Item {
                            id: pi
                            required property var modelData
                            readonly property int rail: remPanel.width < 270 ? 80 : 89
                            width: rcol.width; height: 32
                            HoverHandler { id: pih }
                            Rectangle { anchors { fill: parent; leftMargin: 8; rightMargin: 8 } radius: t.r2
                                        color: pih.hovered ? Qt.alpha(t.ink, .04) : "transparent" }
                            Text { x: 16; width: pi.rail - 22; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                                   text: (pi.modelData.when || "").replace(/^today /, ""); color: t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro }
                            UiIcon { x: pi.rail - 6; anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 13; color: t.ink3 }
                            Text { anchors { left: parent.left; leftMargin: pi.rail + 16; right: pdel.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                   text: pi.modelData.title; textFormat: Text.PlainText; elide: Text.ElideRight; color: t.ink3
                                   font.family: t.sans; font.pixelSize: t.fsSmall }
                            UiIconButton { id: pdel; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                                           icon: "x"; box: 22; iconSize: 13; tip: "Remove"
                                           opacity: pih.hovered ? 1 : 0; enabled: opacity > 0; tint: hovered ? t.danger : t.ink3
                                           Behavior on opacity { NumberAnimation { duration: t.fast } }
                                           onClicked: pim.deleteReminder(pi.modelData.id) }
                        }
                    }
                }
            }
            UiEmpty {
                visible: win.remUp.length === 0 && win.remPast.length === 0
                anchors.centerIn: parent
                icon: "bell"; text: "No reminders"
                hint: "Type “r 10m tea” or “r fri 14:00 stand-up” in the add field."
            }
        }
    }
}
