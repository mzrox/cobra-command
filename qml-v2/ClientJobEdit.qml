// Clients: the open job. Who does it · deadline · what they asked · steps · its own files · what I did, and "Write update" (local AI drafts the client message).
import QtQuick

Column {
    id: je
    property var pg
    property var row: null                               // its live list row: who, deadline (kept fresh by the page)
    property string cid: ""
    property string jid: ""
    property var j: ({})
    property var steps: []
    property string draft: ""
    property bool drafting: false
    property bool draftErr: false
    spacing: 16

    function load() {
        j = JSON.parse(clients.job(cid, jid)); steps = j.steps || []
        ask.load(j.ask || ""); work.load(j.work || "")
    }
    function flush() { ask.flush(); work.flush() }
    function putSteps(s) { steps = s; clients.saveSteps(cid, jid, JSON.stringify(s)) }
    // dictation: the mic button, or Meta+H while this job is on screen, adds a line to "What I did"
    readonly property bool dictHere: visible && win.visible && win.active
    onDictHereChanged: voice.setField(dictHere ? "job" : "")
    Component.onDestruction: voice.setField("")
    readonly property bool listening: voice.target === "job" && voice.state !== "idle"
    function addDictation(text) {
        const s = work.text
        work.text = s + (s !== "" && !s.endsWith("\n") ? "\n" : "") + text
        work.dirty = true; work.flush()
    }
    Connections {
        target: voice
        function onDictated(text, where) { if (where === "job" && je.visible) je.addDictation(text) }
    }
    Connections {
        target: clients
        function onDraft(id, text, fin) {
            if (id !== je.jid) return
            je.draftErr = text.startsWith("!"); je.drafting = !fin
            if (text !== "") je.draft = je.draftErr ? text.replace(/^!\s*/, "") : text
        }
    }

    Flow {
        width: parent.width; spacing: 8
        UiButton { id: whoB; text: je.row && je.row.who ? je.row.who + " is doing it" : "I'm doing it"; icon: "user-round"; size: "sm"; onClicked: je.pg.whoMenu(je.cid, je.jid, whoB) }
        UiButton { id: dueB; readonly property bool late: !!je.row && je.row.dueTone < 0; size: "sm"; icon: "calendar-clock"; variant: late ? "danger" : "secondary"
                   text: je.row && je.row.dueFull ? (late ? "Was due " : "Due ") + je.row.dueFull : "Add a deadline"; onClicked: je.pg.dueMenu(je.cid, je.jid, dueB) }
    }
    ClientText {
        id: ask; width: parent.width; label: "What they asked for"; placeholder: "Paste the client's message here"
        onSave: (s) => clients.updateJob(je.cid, je.jid, JSON.stringify({ask: s}))
    }

    Column {
        width: parent.width; spacing: 2
        Text { text: je.steps.length ? "Steps  " + je.steps.filter(s => s.done).length + "/" + je.steps.length : "Steps"
               color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium; bottomPadding: 4 }
        Repeater {
            model: je.steps
            Rectangle {
                id: sr
                required property var modelData
                required property int index
                width: je.width; height: Math.max(32, st.implicitHeight + 14); radius: t.r2
                color: sh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                HoverHandler { id: sh }
                PlannerCheck {
                    id: sc; size: 16; checked: sr.modelData.done; x: 10; y: 8
                    onToggled: { const a = je.steps.slice(); a[sr.index] = {t: sr.modelData.t, done: !sr.modelData.done}; je.putSteps(a) }
                }
                Text { id: st; anchors { left: sc.right; leftMargin: 10; right: sx.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                       text: sr.modelData.t; wrapMode: Text.Wrap; color: sr.modelData.done ? t.ink3 : t.ink; font.pixelSize: t.fsBody; font.strikeout: sr.modelData.done }
                UiIconButton { id: sx; icon: "x"; tip: "Remove step"; box: 24; iconSize: 13; opacity: sh.hovered ? 1 : 0; enabled: sh.hovered
                               anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                               onClicked: { const a = je.steps.slice(); a.splice(sr.index, 1); je.putSteps(a) } }
            }
        }
        UiInput {
            width: parent.width; h: 34; icon: "plus"; placeholder: "Add a step"
            onAccepted: { if (text.trim() === "") return; const s = text; text = ""; je.putSteps(je.steps.concat([{t: s, done: false}])) }
        }
    }
    Column {
        width: parent.width; spacing: 2
        Text { text: jfl.items.length ? "Files  " + jfl.items.length : "Files"; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium; bottomPadding: 4 }
        ClientFiles { id: jfl; pg: je.pg; jid: je.jid; width: parent.width }
    }
    ClientText { id: work; width: parent.width; label: je.row && je.row.who ? "What was done" : "What I did"; placeholder: "Short notes as you work. “Write update” turns them into the message for the client."
                 onSave: (s) => clients.updateJob(je.cid, je.jid, JSON.stringify({work: s}))
        UiIconButton { icon: je.listening && voice.state === "transcribing" ? "loader-circle" : "mic"; box: 26; iconSize: 14; active: je.listening
                       tint: je.listening ? t.danger : t.ink2
                       tip: je.listening ? (voice.state === "listening" ? "Stop and add what you said" : "Writing it down…") : "Dictate a line (or press Meta+H)"
                       onClicked: { work.flush(); if (voice.state === "listening") voice.stop(); else voice.start("job") } }
    }

    // ── AI draft ──
    Rectangle {
        visible: je.draft !== "" || je.drafting
        width: parent.width; height: dc.implicitHeight + 28; radius: t.r3
        color: Qt.alpha(t.accent, .05); border.width: 1; border.color: Qt.alpha(je.draftErr ? t.danger : t.accent, .28)
        Column {
            id: dc; x: 14; y: 14; width: parent.width - 28; spacing: 12
            Row {
                spacing: 8
                UiIcon { name: je.draftErr ? "circle-alert" : "sparkles"; size: 14; color: je.draftErr ? t.danger : t.accent; anchors.verticalCenter: parent.verticalCenter }
                Text { text: je.draftErr ? "The AI couldn't write it" : je.drafting ? "Writing on this laptop, about a minute…" : "Update for the client. Read it before you send it."
                       color: t.ink2; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            }
            TextEdit {
                id: de; width: parent.width; visible: text !== ""; text: je.draft; readOnly: je.drafting || je.draftErr; wrapMode: TextEdit.Wrap
                color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody; selectByMouse: true; selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
            }
            Row {
                visible: !je.drafting; spacing: 8
                UiButton { visible: !je.draftErr; text: "Copy and save"; icon: "copy"; variant: "primary"; size: "sm"
                           onClicked: { clients.saveMessage(je.cid, "", je.j.title, de.text); clients.copyText(de.text, "message"); je.draft = "" } }
                UiButton { text: "Try again"; icon: "refresh-cw"; size: "sm"; onClicked: { je.drafting = true; je.draft = ""; clients.writeUpdate(je.cid, je.jid) } }
                UiButton { text: "Discard"; variant: "ghost"; size: "sm"; onClicked: je.draft = "" }
            }
        }
    }
    Item {
        width: parent.width; height: 32
        Row {
            spacing: 8
            UiButton { text: "Write update"; icon: "sparkles"; busy: je.drafting; enabled: !je.drafting
                       onClicked: { je.flush(); je.draft = ""; je.drafting = true; clients.writeUpdate(je.cid, je.jid) } }
            UiButton { text: "Hand-over PDF"; icon: "file-text"; variant: "ghost"; onClicked: { je.flush(); clients.handover(je.cid, je.jid) } }
            UiButton { text: "Add to Planner"; icon: "list-plus"; variant: "ghost"; onClicked: clients.toPlanner(je.cid, je.jid) }
        }
    }
}
