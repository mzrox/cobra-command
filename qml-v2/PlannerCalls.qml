// Planner › Calls: record a meeting or call → transcript (Me / Them) → summary + to-dos, all made on this laptop.
// Left: your calls. Right: the open one: summary, to-dos (✓, or send each to the Planner or as a job for a client), transcript.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: cv
    property var page: null
    property bool active: false
    property var rows: []
    property string openId: ""
    property var d: ({})
    property bool showTx: false
    property real now: Date.now()
    readonly property bool rec: calls.state === "recording"
    readonly property bool busy: calls.state === "transcribing" || calls.state === "summarising"

    function reload() { rows = JSON.parse(calls.list()); if (openId === "" && rows.length) open(rows[0].id); else if (openId !== "") d = JSON.parse(calls.get(openId)) }
    function open(id) { openId = id; showTx = false; d = JSON.parse(calls.get(id)) }
    function newItem() { if (rec) calls.stop(); else if (!busy) calls.start() }
    function focusMain() {}
    function flush() {}
    function mmss(ms) { const s = Math.max(0, Math.floor(ms / 1000)); const h = Math.floor(s / 3600)
                        return (h ? h + ":" + String(Math.floor(s / 60) % 60).padStart(2, "0") : Math.floor(s / 60)) + ":" + String(s % 60).padStart(2, "0") }
    onActiveChanged: if (active) reload()
    Connections { target: calls; function onChanged() { if (cv.active) cv.reload() } function onReady(id) { cv.open(id); cv.reload() } }
    Timer { interval: 1000; repeat: true; running: cv.rec && cv.active; onTriggered: cv.now = Date.now() }

    // ── recorder strip ──
    Rectangle {
        id: strip
        width: parent.width; height: 64; radius: t.r3
        color: cv.rec ? Qt.alpha(t.danger, .08) : Qt.alpha(t.ink, .025)
        border.width: 1; border.color: cv.rec ? Qt.alpha(t.danger, .35) : t.line
        Row {
            x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 12
            Rectangle {
                width: 12; height: 12; radius: 6; anchors.verticalCenter: parent.verticalCenter
                color: cv.rec ? t.danger : cv.busy ? t.accent : t.ink4
                SequentialAnimation on opacity { running: cv.rec && cv.active && !cfg.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { to: .35; duration: 700 } NumberAnimation { to: 1; duration: 700 } }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium
                       text: cv.rec ? "Recording  " + cv.mmss(cv.now - calls.startedMs) : calls.state === "transcribing" ? "Writing down what was said…"
                           : calls.state === "summarising" ? "Pulling out the summary and to-dos…" : "Record a meeting or call" }
                Text { color: t.ink3; font.pixelSize: t.fsSmall
                       text: cv.rec ? "Your mic is “Me”, what the laptop plays is “Them”. Let the others know you're taking notes."
                           : cv.busy ? "On this laptop, about a third of the call's length. You can keep working."
                           : "Transcript, summary and to-dos, made and kept encrypted on this laptop. The audio is deleted after." }
            }
        }
        Row {
            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } spacing: 8
            UiButton { visible: cv.rec; text: "Discard"; variant: "ghost"; size: "sm"; confirm: true; onClicked: calls.cancel() }
            UiButton { visible: !cv.busy; text: cv.rec ? "Stop and make notes" : "Start recording"; icon: cv.rec ? "square" : "mic"
                       variant: cv.rec ? "danger" : "primary"; onClicked: cv.newItem() }
        }
    }

    // ── list ──
    ListView {
        id: lv
        anchors { left: parent.left; top: strip.bottom; topMargin: 18; bottom: parent.bottom }
        width: Math.min(320, parent.width * .34)
        clip: true; spacing: 2; model: cv.rows; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}
        delegate: UiRow {
            required property var modelData
            width: lv.width - 8; dense: false
            selected: modelData.id === cv.openId
            icon: "phone-call"; title: modelData.title
            subtitle: modelData.when + "  ·  " + modelData.dur
            onClicked: cv.open(modelData.id)
            UiBadge { visible: modelData.open > 0; text: String(modelData.open); tone: "info" }
        }
    }
    UiEmpty {
        visible: cv.rows.length === 0 && !cv.busy
        anchors { horizontalCenter: parent.horizontalCenter; top: strip.bottom; topMargin: 80 }
        icon: "phone-call"; text: "No calls yet"
        hint: "Press Start recording when a meeting begins (or type  call  in Meta+Space). Stop when it ends; the notes appear here."
    }

    // ── the open call ──
    Flickable {
        id: det
        visible: cv.openId !== "" && !!cv.d.id
        anchors { left: lv.right; leftMargin: 28; right: parent.right; top: strip.bottom; topMargin: 18; bottom: parent.bottom }
        contentHeight: dc.implicitHeight + 20; clip: true; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}
        Column {
            id: dc
            width: det.width - 12; spacing: 18
            Item {
                width: parent.width; height: Math.max(ti.implicitHeight, 34)
                C.TextField {
                    id: ti
                    anchors { left: parent.left; right: acts.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    text: cv.d.title || ""; background: null; leftPadding: 0
                    color: t.ink; font.pixelSize: t.fsHeading + 2; font.weight: Font.DemiBold; selectByMouse: true
                    onEditingFinished: if (text.trim() !== "" && text !== cv.d.title) calls.rename(cv.openId, text)
                }
                Row {
                    id: acts; anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 2
                    UiIconButton { icon: "copy"; tip: "Copy summary and to-dos"; onClicked: clients.copyText(calls.asText(cv.openId), "call notes") }
                    WorkConfirmIcon { label: "Delete these call notes"; onConfirmed: { calls.remove(cv.openId); cv.openId = ""; cv.d = {}; cv.reload() } }
                }
            }
            Text { text: (cv.d.when || "") + "  ·  " + (cv.d.durLabel || ""); color: t.ink3; font.pixelSize: t.fsSmall; topPadding: -12 }
            Column {
                width: parent.width; spacing: 6; visible: !!cv.d.summary
                Text { text: "Summary"; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
                Text { width: parent.width; text: cv.d.summary || ""; wrapMode: Text.Wrap; color: t.ink; font.pixelSize: t.fsBody; lineHeight: 1.25 }
            }
            Column {
                width: parent.width; spacing: 2
                Text { text: (cv.d.todos || []).length ? "To-dos  " + (cv.d.todos || []).length : "No to-dos found"; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium; bottomPadding: 4 }
                Repeater {
                    model: cv.d.todos || []
                    Rectangle {
                        id: tr
                        required property var modelData
                        required property int index
                        width: dc.width; height: Math.max(36, tt.implicitHeight + 16); radius: t.r2
                        color: th.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                        HoverHandler { id: th }
                        PlannerCheck { id: tc; size: 16; x: 10; y: 10; checked: tr.modelData.done; onToggled: { calls.setDone(cv.openId, tr.index, !tr.modelData.done); cv.d = JSON.parse(calls.get(cv.openId)) } }
                        Text { id: tt; anchors { left: tc.right; leftMargin: 10; right: sendB.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                               text: tr.modelData.t; wrapMode: Text.Wrap; color: tr.modelData.done ? t.ink3 : t.ink; font.pixelSize: t.fsBody; font.strikeout: tr.modelData.done }
                        UiButton {
                            id: sendB; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                            size: "sm"; variant: "ghost"
                            text: tr.modelData.sent ? "In " + tr.modelData.sent : "Send to…"; icon: tr.modelData.sent ? "check" : "send"
                            enabled: !tr.modelData.sent
                            onClicked: { sendM.idx = tr.index; sendM.items = [{text: "Planner task", icon: "list-plus", action: "planner"}].concat(cv.clientItems()); sendM.openAt(sendB) }
                        }
                    }
                }
            }
            Column {
                width: parent.width; spacing: 6
                UiButton { text: cv.showTx ? "Hide transcript" : "Show transcript"; icon: cv.showTx ? "chevron-down" : "chevron-right"; variant: "ghost"; size: "sm"; x: -6
                           onClicked: cv.showTx = !cv.showTx }
                TextEdit {
                    visible: cv.showTx; width: parent.width; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                    text: cv.d.transcript || ""; color: t.ink2; font.family: t.sans; font.pixelSize: t.fsBody
                    selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                }
            }
        }
    }
    UiMenu {
        id: sendM
        property int idx: -1
        width: 260
        onTriggered: (k) => { calls.send(cv.openId, idx, k); cv.d = JSON.parse(calls.get(cv.openId)) }
    }
    function clientItems() {
        let r = []
        try { r = JSON.parse(clients.clientNames()) } catch (e) {}
        return r.slice(0, 12).map(c => ({text: "New job for " + c.name, icon: "user-round", action: c.id}))
    }
}
