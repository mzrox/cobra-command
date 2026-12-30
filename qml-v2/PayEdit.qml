// Payments: add or edit one payment. Amount + currency · who pays · what it's for · date added (editable) · paid · note.
import QtQuick
import QtQuick.Controls.Basic as C

ClientDialog {
    id: pe
    property string pid: ""
    property string dir: "in"
    property string cur: "PKR"
    property string date: ""
    property bool paid: false
    property string paidOn: ""
    property bool repeat: false                          // new payment: make it a monthly rule
    property string rec: ""
    property bool repeating: false
    property var names: []
    readonly property bool valid: amt.text.trim() !== "" && pay.amountOk(amt.text)
    title: pid === "" ? "Add payment" : "Edit payment"
    icon: "wallet"
    okText: pid === "" ? "Add" : "Save"
    okEnabled: valid
    boxW: 560
    function iso(d) { return Qt.formatDate(d, "yyyy-MM-dd") }
    function label(d) { return d ? Qt.formatDate(new Date(d + "T12:00:00"), "d MMM yyyy") : "" }
    function start(p, prefill) {
        const m = JSON.parse(pay.meta())
        pid = p ? p.id : ""; dir = p ? p.dir : (prefill && prefill.dir) || "in"
        cur = p ? p.cur : (prefill && prefill.cur) || m.cur; date = p ? p.date : iso(new Date())
        paid = p ? p.paid : false; paidOn = p && p.paid ? iso(new Date()) : ""
        repeat = false; rec = p ? (p.rec || "") : ""; repeating = !!(p && p.repeating)
        amt.text = p ? String(p.amount) : prefill && prefill.amount ? String(prefill.amount) : ""
        who.text = p ? p.who : (prefill && prefill.who) || ""; why.text = p ? p.cause : (prefill && prefill.cause) || ""
        note.load(p ? p.note : "")
        if (p && p.paid) paidOn = pay.paidIso(p.id)
        names = JSON.parse(pay.people(""))
        open = true
        Qt.callLater(() => { amt.focusInput(); amt.input.selectAll() })
    }
    onAccepted: {
        if (!valid) return
        note.flush()
        const f = {amount: amt.text, cur: cur, dir: dir, who: who.text, cause: why.text, date: date, paid: paid, paidOn: paidOn, note: note.text, repeat: pid === "" && repeat}
        if (pid === "" ? pay.add(JSON.stringify(f)) !== "" : pay.update(pid, JSON.stringify(f))) open = false
    }
    component Label: Text { color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium }

    UiSegmented { model: [["in", "Someone pays me", "arrow-down-left"], ["out", "I pay someone", "arrow-up-right"]]; current: pe.dir; onPicked: (k) => pe.dir = k }
    Row {
        width: parent.width; spacing: 12
        Column {
            width: (parent.width - 12) * .5; spacing: 6
            Label { text: "Amount" }
            Row {
                width: parent.width; spacing: 6
                UiButton { id: curB; text: pe.cur; onClicked: curM.openAt(curB); width: 70 }
                UiInput { id: amt; width: parent.width - 76; placeholder: "45000 or 45k"; clearable: false; input.font.family: t.mono; onAccepted: pe.accepted() }
            }
        }
        Column {
            width: (parent.width - 12) * .5; spacing: 6
            Label { text: pe.dir === "in" ? "Who pays you" : "Who you pay" }
            UiInput { id: who; width: parent.width; placeholder: "Name"; onAccepted: pe.accepted(); onTextChanged: if (input.activeFocus) pe.names = JSON.parse(pay.people(text)) }
        }
    }
    Flow {
        visible: pe.names.length > 0 && pe.names.indexOf(who.text) < 0
        width: parent.width; spacing: 6
        Repeater {
            model: pe.names
            Rectangle {
                id: nc
                required property string modelData
                width: nt.implicitWidth + 20; height: 26; radius: 13
                color: nh.hovered ? Qt.alpha(t.ink, .10) : Qt.alpha(t.ink, .05)
                Text { id: nt; anchors.centerIn: parent; text: nc.modelData; color: t.ink2; font.pixelSize: t.fsSmall }
                HoverHandler { id: nh; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; onClicked: who.text = nc.modelData }
            }
        }
    }
    Column {
        width: parent.width; spacing: 6
        Label { text: "What it's for" }
        UiInput { id: why; width: parent.width; placeholder: "Logo design, rent, June classes…"; onAccepted: pe.accepted() }
    }
    Row {
        width: parent.width; spacing: 12
        Column {
            width: (parent.width - 12) * .5; spacing: 6
            Label { text: "Date added" }
            UiButton { id: dB; text: pe.label(pe.date); icon: "calendar"; width: parent.width; onClicked: dPop.openFor(pe.date, dB) }
        }
        Column {
            width: (parent.width - 12) * .5; spacing: 6
            Label { text: "Paid" }
            Item {
                width: parent.width; height: 32
                UiToggle { id: pt; on: pe.paid; anchors.verticalCenter: parent.verticalCenter
                           onToggled: { pe.paid = !pe.paid; pe.paidOn = pe.paid ? pe.iso(new Date()) : "" } }
                UiButton { visible: pe.paid; anchors { left: pt.right; leftMargin: 10; verticalCenter: parent.verticalCenter } id: pB
                           text: "on " + pe.label(pe.paidOn); size: "sm"; variant: "ghost"; onClicked: pPop.openFor(pe.paidOn, pB) }
                Text { visible: !pe.paid; anchors { left: pt.right; leftMargin: 10; verticalCenter: parent.verticalCenter } text: "Not paid yet"; color: t.ink3; font.pixelSize: t.fsSmall }
            }
        }
    }
    Item {
        width: parent.width; height: 32
        visible: pe.pid === "" || pe.repeating
        UiToggle { id: rt; visible: pe.pid === ""; on: pe.repeat; onToggled: pe.repeat = !pe.repeat; anchors.verticalCenter: parent.verticalCenter }
        UiIcon { visible: pe.pid !== ""; name: "repeat"; size: 15; color: t.accent; anchors.verticalCenter: parent.verticalCenter }
        Text {
            anchors { left: parent.left; leftMargin: 52; right: stopB.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight; font.pixelSize: t.fsSmall
            color: pe.repeat || pe.repeating ? t.ink2 : t.ink3
            text: {
                const n = pe.date ? Number(pe.date.slice(8, 10)) : 1
                const th = (n % 10 === 1 && n !== 11) ? "st" : (n % 10 === 2 && n !== 12) ? "nd" : (n % 10 === 3 && n !== 13) ? "rd" : "th"
                return pe.pid === "" ? "Repeats every month, added by itself on the " + n + th : "Repeats every month"
            }
        }
        UiButton { id: stopB; visible: pe.repeating; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                   text: "Stop repeating"; size: "sm"; variant: "ghost"; onClicked: { pay.stopRecurring(pe.rec); pe.repeating = false } }
    }
    ClientText { id: note; width: parent.width; label: "Note (optional)"; minH: 52; placeholder: "Invoice number, bank, anything to remember" }

    UiMenu {
        id: curM; width: 150
        items: JSON.parse(pay.meta()).currencies.map(c => ({text: c, icon: c === pe.cur ? "check" : "", action: c}))
        onTriggered: (k) => pe.cur = k
    }
    PayDate { id: dPop; onPicked: (d) => pe.date = d }
    PayDate { id: pPop; onPicked: (d) => pe.paidOn = d }
}
