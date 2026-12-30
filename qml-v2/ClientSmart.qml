// Clients: the one box. Type or paste anything; it guesses job / login / note and says what it will save. Tab changes it, ↵ saves, ⇧↵ new line.
import QtQuick
import QtQuick.Controls.Basic as C

Rectangle {
    id: sb
    property var pg
    property string forced: ""                           // the kind you picked yourself
    readonly property string kind: forced !== "" ? forced : has ? clients.guess(ta.text) : "job"
    readonly property bool has: ta.text.trim() !== ""
    readonly property bool wide: has || forced !== ""
    readonly property var kinds: [["job", pg.mine ? "To do" : "Job", "list-checks"], ["login", "Login", "key-round"], ["note", "Note", "notebook-text"]].concat(pg.mine ? [] : [["message", "Message", "message-square"]])
    function focusBox(k) { forced = k || ""; ta.forceActiveFocus() }
    function setText(s) { ta.text = s; ta.forceActiveFocus(); ta.cursorPosition = ta.length }
    function save() {
        if (!has) return
        const k = kind, long = ta.text.trim().length > 110 || ta.text.trim().indexOf("\n") > 0
        const id = clients.capture(pg.selId, k, ta.text)
        ta.text = ""; forced = ""
        if (id === "") return
        if (k === "login") pg.openLogin = id
        else if (k === "note" || (k === "job" && long)) pg.openItem(k, id)
    }
    function cycle(n) { const i = kinds.findIndex(k => k[0] === kind); forced = kinds[(i + n + kinds.length) % kinds.length][0] }
    height: ed.height + (wide ? 42 : 0); radius: t.r3
    color: ta.activeFocus ? Qt.lighter(t.raised, 1.06) : hh.hovered ? Qt.lighter(t.raised, 1.04) : t.raised
    border.width: 1; border.color: ta.activeFocus ? Qt.alpha(t.accent, .55) : t.line
    Behavior on border.color { ColorAnimation { duration: t.fast } }
    HoverHandler { id: hh }
    signal addKind(string kind)
    UiIconButton { id: pb; x: 6; y: 7; icon: "plus"; tip: "Add…"; onClicked: addM.openAt(pb) }
    UiMenu {
        id: addM; width: 210
        items: [{text: sb.pg.mine ? "Something to do" : "Job", icon: "list-checks", action: "jobs"}, {text: "Login", icon: "key-round", action: "logins"}, {text: "Note", icon: "notebook-text", action: "notes"}]
            .concat(sb.pg.mine ? [] : [{text: "Message", icon: "message-square", action: "messages"}]).concat([{text: "Website", icon: "globe", action: "site"}, {text: "Files", icon: "paperclip", action: "files"}, {text: "Paste screenshot", icon: "clipboard-paste", action: "shot"}])
        property string next: ""                         // run after closing: a closing popup gives the keyboard back to the box first
        onTriggered: (k) => next = k
        onClosed: { const k = next; next = ""; if (k !== "") sb.addKind(k) }
    }
    Flickable {
        id: ed
        x: 38; width: parent.width - 46; height: Math.min(170, Math.max(44, ta.implicitHeight))
        contentHeight: ta.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
        C.TextArea {
            id: ta
            width: ed.width; height: Math.max(ed.height, implicitHeight)
            onCursorRectangleChanged: { const r = cursorRectangle; if (r.y < ed.contentY) ed.contentY = r.y; else if (r.y + r.height + 12 > ed.contentY + ed.height) ed.contentY = r.y + r.height + 12 - ed.height }
            background: null; wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
            color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody; topPadding: 14; bottomPadding: 12; leftPadding: 4
            placeholderText: sb.width < 440 ? "Type or paste anything" : sb.pg.mine ? "Type or paste anything: a login, a note, something to do" : "Type or paste anything: a job, a login, a note, the client's message"; placeholderTextColor: t.ink3
            selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
            onTextChanged: if (text === "") sb.forced = ""
            Keys.onPressed: (e) => {
                if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) { e.accepted = true; sb.save() }
                else if (e.key === Qt.Key_Tab && sb.wide) { e.accepted = true; sb.cycle(1) }
                else if (e.key === Qt.Key_Backtab && sb.wide) { e.accepted = true; sb.cycle(-1) }
                else if (e.matches(StandardKey.Paste) && clients.clipHasImage()) { e.accepted = true; clients.pasteImage(sb.pg.selId) }
            }
        }
    }
    Item {
        visible: sb.wide; y: ed.height; width: parent.width; height: 42
        Row {
            id: ch; x: 12; y: 4; spacing: 4
            Repeater {
                model: sb.kinds
                Rectangle {
                    id: chip
                    required property var modelData
                    readonly property bool cur: sb.kind === modelData[0]
                    width: cr.implicitWidth + 18; height: 26; radius: t.r2
                    color: cur ? Qt.alpha(t.accent, .16) : cha.hovered ? Qt.alpha(t.ink, .07) : "transparent"
                    Row { id: cr; anchors.centerIn: parent; spacing: 6
                          UiIcon { name: chip.modelData[2]; size: 13; color: chip.cur ? t.accent : t.ink3; anchors.verticalCenter: parent.verticalCenter }
                          Text { text: chip.modelData[1]; color: chip.cur ? t.ink : t.ink2; font.pixelSize: t.fsSmall; font.weight: chip.cur ? Font.Medium : Font.Normal; anchors.verticalCenter: parent.verticalCenter } }
                    HoverHandler { id: cha; cursorShape: Qt.PointingHandCursor }
                    MouseArea { anchors.fill: parent; onClicked: { sb.forced = chip.modelData[0]; ta.forceActiveFocus() } }
                }
            }
        }
        UiButton { id: sv; anchors { right: parent.right; rightMargin: 8 } y: 3; text: "Save"; size: "sm"; variant: "primary"; enabled: sb.has; onClicked: sb.save() }
        Text { anchors { left: ch.right; leftMargin: 12; right: sv.left; rightMargin: 12 } y: 10; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
               visible: width > 60; text: sb.has ? clients.preview(sb.kind, ta.text) : ""; color: t.ink3; font.pixelSize: t.fsSmall; textFormat: Text.PlainText }
    }
}
