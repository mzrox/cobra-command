// Planner — tasks · notes · journal · habits · snippets. Header + sub-view switcher; each sub-view is created the first
// time it's shown and kept (half-typed text and scroll survive). Unsaved edits flush on hide / sub-view switch.
import QtQuick
import QtQuick.Layouts

Item {
    id: page
    property bool active: false
    property string sub: "tasks"                           // tasks | notes | journal | habits | snippets | calls
    property string pendingNote: ""                        // "note:<name>" requests waiting for the Notes view
    readonly property var subs: [["tasks", "Tasks", "list-checks"], ["notes", "Notes", "notebook-pen"], ["journal", "Journal", "book-open"],
                                 ["habits", "Habits", "repeat"], ["snippets", "Snippets", "text-quote"], ["calls", "Calls", "phone-call"]]

    function subItem(k) { for (let i = 0; i < loaders.count; i++) { const l = loaders.itemAt(i); if (l && l.key === k) return l.item } return null }
    function flushAll() { for (let i = 0; i < loaders.count; i++) { const l = loaders.itemAt(i); if (l && l.item && l.item.flush) l.item.flush() } }
    function focusMain() { const it = subItem(sub); if (it && it.focusMain) it.focusMain() }
    function newItem() { const it = subItem(sub); if (it && it.newItem) it.newItem() }
    function openNote(name) { pendingNote = name; sub = "notes"; const it = subItem("notes"); if (it) it.takePending() }

    onSubChanged: flushAll()
    onActiveChanged: if (!active) flushAll()
    Component.onCompleted: {
        const d = journal.devStart()                       // dev: HUD_JOURNAL_START=<sub> renders that sub-view
        if (subs.some(x => x[0] === d)) sub = d
    }
    Connections { target: win; function onFlushRequested() { page.flushAll() }
                  function onFocusRequested(v) {
                      if (v.startsWith("note:")) page.openNote(v.slice(5))
                      else if (v === "organize") Qt.callLater(page.focusMain)
                      else if (v === "calls") page.sub = "calls"
                  } }
    Connections { target: journal; function onOpenRequest(p) { if (p === "journal" || p === "habits") page.sub = p } }

    Shortcut { sequence: "Ctrl+N"; enabled: page.active; onActivated: page.newItem() }
    Repeater {
        model: 6
        Item { required property int index
               Shortcut { sequence: "Alt+" + (index + 1); enabled: page.active; onActivated: page.sub = page.subs[index][0] } }
    }

    readonly property int overdue: win.taskList.filter(x => x.section === "overdue").length
    readonly property string context: {
        const s = win.st, parts = []
        parts.push(s.open ? s.open + " open" : "No open tasks")
        if (page.overdue) parts.push(page.overdue + " overdue")
        else if (s.today) parts.push(s.today + " due today")
        parts.push(s.rems ? s.rems + (s.rems === 1 ? " reminder" : " reminders") : "no reminders")
        parts.push(s.notes + (s.notes === 1 ? " note" : " notes"))
        return parts.join("  ·  ")
    }

    // ── header ──
    Item {
        id: head
        x: 36; y: 28; width: parent.width - 72; height: 58
        Column {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            spacing: 6
            Text { text: "Planner"; color: t.ink; font.family: t.sans; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
            Text { text: page.context; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsBody; font.features: { "tnum": 1 } }
        }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 10
            UiKbd { keys: "Ctrl N"; anchors.verticalCenter: parent.verticalCenter }
            UiButton {
                anchors.verticalCenter: parent.verticalCenter
                variant: page.sub === "calls" && calls.state === "recording" ? "danger" : "primary"
                icon: page.sub === "journal" ? "pen-line" : page.sub === "calls" ? (calls.state === "recording" ? "square" : "mic") : "plus"
                enabled: page.sub !== "calls" || calls.state === "idle" || calls.state === "recording"
                text: page.sub === "calls" ? (calls.state === "recording" ? "Stop and make notes" : "Record a call")
                    : ({tasks: "New task", notes: "New note", journal: "Write today", habits: "New habit", snippets: "New snippet"})[page.sub]
                onClicked: page.newItem()
            }
        }
    }

    UiSegmented {
        id: seg
        anchors { left: head.left; top: head.bottom; topMargin: 18 }
        model: page.subs
        current: page.sub
        onPicked: (k) => page.sub = k
    }

    Item {
        id: body
        anchors { left: head.left; right: head.right; top: seg.bottom; topMargin: 22; bottom: parent.bottom; bottomMargin: 22 }
        Repeater {
            id: loaders
            model: [["tasks", "PlannerTasks.qml"], ["notes", "PlannerNotes.qml"], ["journal", "PlannerJournal.qml"],
                    ["habits", "PlannerHabits.qml"], ["snippets", "PlannerSnippets.qml"], ["calls", "PlannerCalls.qml"]]
            Loader {
                required property var modelData
                readonly property string key: modelData[0]
                readonly property bool current: page.sub === key
                property bool visited: false
                anchors.fill: parent
                visible: current
                active: visited || current
                onCurrentChanged: if (current) visited = true
                Component.onCompleted: if (current) visited = true
                source: modelData[1]
                onLoaded: {
                    item.page = page
                    item.active = Qt.binding(() => current && page.active)
                }
            }
        }
    }
}
