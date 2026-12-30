// Payments: money people owe you and money you owe, added by hand. Quick add box (“45k logo from Ali”), Not paid / Paid lists by month,
// click a payment to edit it (amount, who, what for, date added, paid). Backend: payments.py (`pay`), encrypted on this laptop.
import QtQuick
import QtQuick.Controls.Basic as C
import "WorkSync.js" as WS

Item {
    id: pg
    property bool active: false
    readonly property int pad: 36
    property string show: "open"
    property var m: ({loaded: false, total: 0, open: 0, paid: 0, owedToMe: "", iOwe: ""})
    property string _raw: ""
    property var guess: ({})

    function reload() {
        m = JSON.parse(pay.meta())
        if (show === "months") { mon.reload(); return }
        const j = pay.list(show, find.text)
        if (j !== _raw) { _raw = j; WS.sync(lm, JSON.parse(j), "id") }
    }
    function submit() {
        const s = qa.text.trim(); if (s === "") return
        const g = JSON.parse(pay.quick(s))
        if (!g.amount) { ed.start(null, {cause: s}); qa.text = ""; return }
        if (pay.add(JSON.stringify(g)) !== "") { qa.text = ""; if (show === "paid") show = "open" }
    }
    onShowChanged: reload()
    function takePending() { const id = pay.takePending(); if (id === "") return; if (find.text !== "") find.text = ""; const p = JSON.parse(pay.get(id)); if (p.id) { if (show !== (p.paid ? "paid" : "open")) show = p.paid ? "paid" : "open"; ed.start(p, null) } }
    onActiveChanged: if (active) { pay.activate(); reload(); takePending() }
    Component.onCompleted: { pay.activate(); reload(); takePending() }
    Connections { target: pay; function onChanged() { pg.reload() } function onOpenRequested() { if (pg.active) pg.takePending() } }
    Shortcut { enabled: pg.active && !ed.open; sequence: "Ctrl+N"; onActivated: ed.start(null, null) }
    ListModel { id: lm }

    // ── header ──
    Item {
        id: head
        x: pg.pad; y: 28; width: pg.width - pg.pad * 2; height: 40
        Text { id: h1; anchors.verticalCenter: parent.verticalCenter; text: "Payments"; color: t.ink; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 6
            UiIconButton { id: moreB; icon: "ellipsis"; box: 32; tip: "More"; onClicked: moreM.openAt(moreB) }
            UiButton { text: "Add payment"; icon: "plus"; variant: "primary"; onClicked: ed.start(null, null) }
        }
    }
    UiMenu { id: moreM; width: 220
             items: [{text: "Monthly payments", icon: "repeat", action: "rec"}, {text: "Invoice details…", icon: "file-text", action: "inv"},
                     {text: "Export CSV for an accountant", icon: "sheet", action: "csv"}].concat(pg.m.trash > 0 ? [{text: "Undo last delete", icon: "undo-2", action: "undo"}] : [])
             onTriggered: (k) => { if (k === "inv") invSet.start(""); else if (k === "rec") recDlg.start(); else if (k === "csv") pay.exportCsv(); else pay.undoDelete() } }
    PayRecurring { id: recDlg; anchors.fill: parent }
    function invoice(id) { if (pay.invoice(id) === "setup") invSet.start(id) }
    PayInvoiceSetup { id: invSet; anchors.fill: parent; onSaved: (id) => pg.invoice(id) }

    // ── totals: what is still open, both ways ──
    Row {
        id: sums
        anchors { left: head.left; top: head.bottom; topMargin: 18 }
        spacing: 12
        visible: pg.m.total > 0
        component Sum: Rectangle {
            id: sm
            property string icon: ""
            property string label: ""
            property string value: ""
            property color tone: t.ink
            width: Math.max(220, sc.implicitWidth + 36); height: 64; radius: t.r3
            color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
            Column {
                id: sc; x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                Row { spacing: 6
                      UiIcon { name: sm.icon; size: 13; color: sm.tone; anchors.verticalCenter: parent.verticalCenter }
                      Text { text: sm.label; color: t.ink3; font.pixelSize: t.fsSmall } }
                Text { text: sm.value || "Nothing"; color: sm.value ? t.ink : t.ink3; font.family: t.mono; font.pixelSize: t.fsTitle; font.features: { "tnum": 1 } }
            }
        }
        Sum { icon: "arrow-down-left"; tone: t.success; label: "People owe you" + (pg.m.nIn ? "  ·  " + pg.m.nIn : ""); value: pg.m.owedToMe }
        Sum { icon: "arrow-up-right"; tone: t.warning; label: "You owe" + (pg.m.nOut ? "  ·  " + pg.m.nOut : ""); value: pg.m.iOwe }
    }

    // ── quick add ──
    UiInput {
        id: qa
        anchors { left: head.left; right: head.right; top: sums.visible ? sums.bottom : head.bottom; topMargin: 20 }
        h: 42; icon: "plus"; placeholder: "Add one: “45k logo design from Ali” or “5000 rs to Hamza for rent”"
        onAccepted: pg.submit()
        onTextChanged: pg.guess = text.trim() ? JSON.parse(pay.quick(text)) : ({})
    }
    Item {
        id: hint
        anchors { left: qa.left; leftMargin: 4; right: qa.right; top: qa.bottom; topMargin: 8 }
        height: 20
        Row {
            visible: !!pg.guess.amount; spacing: 8; anchors.verticalCenter: parent.verticalCenter
            UiIcon { name: pg.guess.dir === "out" ? "arrow-up-right" : "arrow-down-left"; size: 13; color: pg.guess.dir === "out" ? t.warning : t.success; anchors.verticalCenter: parent.verticalCenter }
            Text { color: t.ink2; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter
                   text: (pg.guess.money || "") + "  ·  " + (pg.guess.dir === "out" ? (pg.guess.who ? "you pay " + pg.guess.who : "you pay") : (pg.guess.who ? pg.guess.who + " pays you" : "someone pays you"))
                         + (pg.guess.cause ? "  ·  for " + pg.guess.cause : "") + "  ·  today" }
            Text { text: "↵ adds  ·  click it later to change anything"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        }
        Text { visible: !pg.guess.amount && qa.text.trim() !== ""; text: "Start with an amount, or press ↵ to fill in the form"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
    }

    // ── list ──
    Item {
        id: bar
        anchors { left: head.left; right: head.right; top: hint.bottom; topMargin: 16 }
        height: 34
        visible: pg.m.total > 0
        UiSegmented {
            model: [["open", "Not paid", "circle-dashed", pg.m.open], ["paid", "Paid", "circle-check"], ["all", "All", "list"], ["months", "Months", "calendar-days"]]
            current: pg.show; onPicked: (k) => pg.show = k
        }
        UiInput { id: find; visible: pg.show !== "months"; anchors.right: parent.right; width: 240; h: 34; icon: "search"; placeholder: "Find a payment"; onTextChanged: pg.reload() }
        UiButton { visible: pg.show === "months"; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                   text: "Export CSV"; icon: "download"; size: "sm"; onClicked: pay.exportCsv() }
    }
    PayMonths {
        id: mon
        anchors { left: head.left; right: head.right; top: bar.bottom; topMargin: 14; bottom: parent.bottom; bottomMargin: 16 }
        visible: pg.m.total > 0 && pg.show === "months"
        onPickPerson: (who) => { pg.show = "open"; find.text = who }
    }
    ListView {
        id: lv
        anchors { left: head.left; right: head.right; top: bar.bottom; topMargin: 10; bottom: parent.bottom; bottomMargin: 16 }
        visible: pg.m.total > 0 && pg.show !== "months"
        clip: true; spacing: 2; model: lm; boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 600
        C.ScrollBar.vertical: UiScrollBar {}
        section.property: "month"
        section.delegate: Item {
            required property string section
            width: lv.width; height: 38
            Text { x: 12; anchors { bottom: parent.bottom; bottomMargin: 8 } text: parent.section; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
        }
        delegate: Rectangle {
            id: row
            required property var model
            readonly property bool incoming: model.dir === "in"
            width: lv.width - 10; height: 58; radius: t.r2
            color: ma.pressed ? Qt.alpha(t.ink, .08) : rh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
            Behavior on color { ColorAnimation { duration: t.fast } }
            HoverHandler { id: rh; cursorShape: Qt.PointingHandCursor }
            MouseArea { id: ma; anchors.fill: parent; onClicked: ed.start(JSON.parse(pay.get(row.model.id)), null) }
            Rectangle {
                id: ic; x: 12; width: 32; height: 32; radius: 16; anchors.verticalCenter: parent.verticalCenter
                color: Qt.alpha(row.model.paid ? t.ink : row.incoming ? t.success : t.warning, row.model.paid ? .05 : .12)
                UiIcon { anchors.centerIn: parent; name: row.model.paid ? "check" : row.incoming ? "arrow-down-left" : "arrow-up-right"; size: 15
                         color: row.model.paid ? t.ink3 : row.incoming ? t.success : t.warning }
            }
            Column {
                anchors { left: ic.right; leftMargin: 14; right: amtT.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
                spacing: 4
                Text { width: parent.width; text: row.model.cause || (row.incoming ? "Payment to you" : "Payment you make"); elide: Text.ElideRight
                       color: row.model.paid ? t.ink2 : t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium }
                Text {
                    width: parent.width; elide: Text.ElideRight; font.pixelSize: t.fsSmall; color: t.ink3
                    text: (row.model.rec ? "↻ monthly  ·  " : "") + [row.incoming ? (row.model.who ? row.model.who + " pays you" : "") : (row.model.who ? "you pay " + row.model.who : ""),
                           "added " + row.model.dateLabel, row.model.paid ? "paid " + row.model.paidOn : row.model.age].filter(x => x).join("  ·  ")
                }
            }
            Text {
                id: amtT
                anchors { right: acts.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
                text: (row.incoming ? "+ " : "− ") + row.model.money
                color: row.model.paid ? t.ink3 : row.incoming ? t.success : t.ink
                font.family: t.mono; font.pixelSize: t.fsHeading; font.features: { "tnum": 1 }
            }
            Row {
                id: acts
                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                spacing: 2
                width: rh.hovered ? implicitWidth : 0; opacity: rh.hovered ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: t.fast } }
                UiIconButton { visible: row.incoming; icon: "file-text"; box: 30; iconSize: 15; anchors.verticalCenter: parent.verticalCenter
                               tip: row.model.inv ? "Invoice " + row.model.inv + " (opens it and copies the PDF)" : "Make an invoice (opens it and copies the PDF)"
                               onClicked: pg.invoice(row.model.id) }
                UiButton { text: row.model.paid ? "Not paid" : "Paid"; icon: row.model.paid ? "undo-2" : "check"; size: "sm"; variant: row.model.paid ? "ghost" : "secondary"
                           anchors.verticalCenter: parent.verticalCenter; onClicked: pay.setPaid(row.model.id, !row.model.paid) }
                WorkConfirmIcon { label: "Delete payment"; box: 30; onConfirmed: pay.remove(row.model.id) }
            }
        }
    }
    UiEmpty {
        visible: pg.m.loaded && (pg.m.total === 0 || lm.count === 0)
        anchors { horizontalCenter: parent.horizontalCenter; top: pg.m.total === 0 ? hint.bottom : bar.bottom; topMargin: pg.m.total === 0 ? 70 : 60 }
        icon: find.text !== "" ? "search" : pg.m.total === 0 ? "wallet" : pg.show === "open" ? "circle-check" : "wallet"
        text: find.text !== "" ? "No payment matches “" + find.text + "”" : pg.m.total === 0 ? "No payments yet"
            : pg.show === "open" ? "Everything is paid" : "Nothing marked paid yet"
        hint: pg.m.total === 0 ? "Type one in the box above, or press Add payment. Money people owe you and money you owe both go here. Encrypted on this laptop." : ""
        actionText: find.text !== "" ? "Clear search" : ""
        onAction: find.text = ""
    }
    Text { visible: !!pg.m.error; anchors.centerIn: parent; text: pg.m.error || ""; color: t.danger; font.pixelSize: t.fsBody }

    PayEdit { id: ed; anchors.fill: parent }
}
