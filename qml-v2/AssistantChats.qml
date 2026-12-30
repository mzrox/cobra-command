// Conversations column: title + new, search (↑/↓/Enter), chat list (double-click to rename, hover → delete), Brain entry.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: ch
    property var page
    property alias filter: search.text
    property int hi: -1                                    // keyboard highlight while searching
    function focusSearch() { search.focusInput() }

    UiSection {
        id: head
        width: parent.width; title: "Chats"; count: ch.page.sessCount ? String(ch.page.sessCount) : ""
        UiIconButton { icon: "square-pen"; tip: "New chat  (Ctrl+Shift+N)"; box: 28; iconSize: 15; onClicked: ch.page.newChat() }
    }
    UiInput {
        id: search
        anchors { top: head.bottom; topMargin: 8 }
        width: parent.width; h: 32; icon: "search"; placeholder: "Search chats"
        onTextChanged: { ch.page.syncSessions(); ch.hi = -1 }
        input.Keys.onPressed: (e) => {
            const n = list.count
            if (e.key === Qt.Key_Down && n) { ch.hi = Math.min(n - 1, ch.hi + 1); list.positionViewAtIndex(ch.hi, ListView.Contain); e.accepted = true }
            else if (e.key === Qt.Key_Up && n) { ch.hi = Math.max(0, ch.hi - 1); list.positionViewAtIndex(ch.hi, ListView.Contain); e.accepted = true }
            else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && n) {
                const r = ch.page.sessModel.get(Math.max(0, ch.hi)); if (r) ch.page.open(r.sid); e.accepted = true
            }
        }
    }

    ListView {
        id: list
        anchors { top: search.bottom; topMargin: 10; bottom: brainRow.top; bottomMargin: 8 }
        width: parent.width
        clip: true; spacing: 1
        boundsBehavior: Flickable.StopAtBounds
        model: ch.page.sessModel
        C.ScrollBar.vertical: UiScrollBar {}
        delegate: UiRow {
            id: row
            required property string sid
            required property string name
            required property string sub
            required property int index
            property bool renaming: false
            width: ListView.view.width - 2
            title: renaming ? "" : row.name
            subtitle: row.sub
            selected: row.sid === ch.page.sid
            color: selected ? Qt.alpha(t.accent, .13) : ch.hi === index ? Qt.alpha(t.ink, .06) : hovered ? Qt.alpha(t.ink, .045) : "transparent"
            onClicked: ch.page.open(row.sid)
            onDoubleClicked: { renaming = true; ren.text = row.name; ren.forceActiveFocus(); ren.selectAll() }
            property bool hoveredOnce: false
            onHoveredChanged: if (hovered) hoveredOnce = true
            Loader {                                      // fixed size: loading it never reflows the title
                width: 26; height: 26
                active: row.hoveredOnce || row.selected
                sourceComponent: AssistantDeleteButton { box: 26; iconSize: 13; what: "Delete chat"; onConfirmed: ai.deleteSession(row.sid) }
            }
            TextInput {
                id: ren
                visible: row.renaming
                x: 12; y: 7; width: row.width - 60
                color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody; font.weight: Font.Medium
                selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink; selectByMouse: true; clip: true
                Rectangle { anchors { left: parent.left; right: parent.right; top: parent.bottom; topMargin: 2 } height: 1; color: t.accent }
                onAccepted: { ai.renameSession(row.sid, text); row.renaming = false }
                onActiveFocusChanged: if (!activeFocus) row.renaming = false
                Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }
                Keys.onEscapePressed: row.renaming = false
            }
        }
        Column {
            visible: list.count === 0
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 28 }
            width: parent.width - 16
            spacing: 6
            UiIcon { anchors.horizontalCenter: parent.horizontalCenter; name: ch.filter !== "" ? "search" : "message-square"; size: 16; color: t.ink4 }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: t.ink3
                   font.family: t.sans; font.pixelSize: t.fsSmall
                   text: ch.filter !== "" ? "No chat matches “" + ch.filter + "”" : "No chats yet. Your first message starts one." }
        }
    }

    // Brain entry (PIN-locked)
    UiRow {
        id: brainRow
        anchors.bottom: parent.bottom
        width: parent.width; dense: true
        icon: ch.page.unlocked ? "lock-open" : "lock-keyhole"
        iconColor: ch.page.unlocked ? t.accent : t.ink3
        title: "Brain"
        alwaysShowActions: true
        onClicked: ch.page.toggleBrain()
        UiKbd { keys: "Ctrl B" }
    }
    Rectangle { anchors { bottom: brainRow.top; bottomMargin: 4 } width: parent.width; height: 1; color: t.line }
}
