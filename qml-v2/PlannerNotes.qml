// Planner › Notes: searchable list (title · preview · relative time) + a calm markdown writing surface.
// Autosave 700 ms after the last keystroke, flush on note switch / sub-view switch / window hide. Rename via the title field.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "PlannerSync.js" as S

Item {
    id: nt
    property var page: null
    property bool active: false
    property string openName: ""

    function flush() { editor.flush() }
    function focusMain() { if (openName !== "") editor.focusEnd(); else fq.focusInput() }
    function newItem() {
        editor.flush()
        const n = pim.newNote()
        win.refreshPim()
        open(n)
        editor.focusEnd()
    }
    function open(name) {
        if (name === openName) return
        editor.flush()
        openName = name
        editor.setText(name !== "" ? pim.readNote(name) : "")
        titleField.text = name
    }
    function takePending() {
        if (!page || page.pendingNote === "") return
        const n = page.pendingNote
        page.pendingNote = ""
        win.refreshPim(); sync()
        open(n)
        Qt.callLater(editor.focusEnd)
    }

    // ── data ──
    ListModel { id: noteModel }
    function sync() {
        const q = fq.text.trim().toLowerCase()
        const arr = win.noteList.filter(n => q === "" || n.name.toLowerCase().includes(q) || (n.snippet || "").toLowerCase().includes(q))
        S.sync(noteModel, arr.map(n => ({name: n.name, snippet: S.plain(n.snippet || ""), ago: n.ago || ""})), "name")
    }
    function indexOf(name) { for (let i = 0; i < noteModel.count; i++) if (noteModel.get(i).name === name) return i; return -1 }
    function step(d) {
        if (noteModel.count === 0) return
        const i = Math.max(0, Math.min(noteModel.count - 1, indexOf(openName) + d))
        open(noteModel.get(i).name); list.positionViewAtIndex(i, ListView.Contain)
    }
    function afterListChange() {
        sync()
        if (openName !== "" && !win.noteList.some(n => n.name === openName)) { editor.setText(""); openName = ""; titleField.text = "" }
        else if (openName !== "" && !editor.dirty && !editor.area.activeFocus) {          // written elsewhere (CLI, palette jot)
            const txt = pim.readNote(openName)
            if (txt !== editor.text) editor.setText(txt)
        }
    }
    onActiveChanged: if (active) {
        afterListChange()
        if (page && page.pendingNote !== "") takePending()
        else if (openName === "" && noteModel.count) open(noteModel.get(0).name)
    }
    Component.onCompleted: { sync(); takePending() }
    Connections { target: win; enabled: nt.active; function onNoteListChanged() { nt.afterListChange() } }

    RowLayout {
        anchors.fill: parent
        spacing: 20

        // ════ list ════
        Item {
            Layout.preferredWidth: Math.max(230, Math.min(300, nt.width * 0.3)); Layout.fillHeight: true
            UiInput {
                id: fq
                width: parent.width; icon: "search"; placeholder: "Search notes"
                onTextChanged: nt.sync()
                onAccepted: { if (noteModel.count) { if (nt.indexOf(nt.openName) < 0) nt.open(noteModel.get(0).name); editor.focusEnd() } }
                Keys.onDownPressed: nt.step(1)
                Keys.onUpPressed: nt.step(-1)
            }
            ListView {
                id: list
                anchors { left: parent.left; right: parent.right; top: fq.bottom; topMargin: 10; bottom: parent.bottom }
                clip: true; spacing: 2
                model: noteModel
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                C.ScrollBar.vertical: UiScrollBar {}
                delegate: UiRow {
                    id: nr
                    required property string name
                    required property string snippet
                    required property string ago
                    width: list.width - 8
                    title: name; subtitle: snippet || "Empty note"; meta: ago
                    selected: name === nt.openName
                    onClicked: nt.open(name)
                    onDoubleClicked: { nt.open(name); editor.focusEnd() }
                    UiIconButton { icon: "trash-2"; box: 26; iconSize: 14; tip: "Move to trash"; tint: hovered ? t.danger : t.ink2
                                   enabled: nr.hovered || nr.selected
                                   onClicked: { if (nr.name === nt.openName) { editor.flush(); editor.setText(""); nt.openName = "" }
                                                pim.trashNote(nr.name); win.refreshPim(); win.say("Note moved to trash") } }
                }
                UiEmpty {
                    visible: list.count === 0
                    anchors.centerIn: parent
                    icon: fq.text.trim() === "" ? "notebook-pen" : "search"
                    text: fq.text.trim() === "" ? "No notes yet" : "No matching notes"
                    hint: fq.text.trim() === "" ? "Notes are plain markdown files in ~/Notes. Start one with Ctrl N or “n title” in the add field." : ""
                    actionText: fq.text.trim() === "" ? "New note" : ""
                    onAction: nt.newItem()
                }
            }
        }

        // ════ editor ════
        Rectangle {
            Layout.fillWidth: true; Layout.fillHeight: true
            radius: t.r3; color: Qt.alpha(t.ink, .018)

            Item {
                id: ehead
                visible: nt.openName !== ""
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 10; rightMargin: 10; topMargin: 10 }
                height: 40
                C.TextField {
                    id: titleField
                    anchors { left: parent.left; right: eacts.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    height: 36
                    leftPadding: 10; rightPadding: 10
                    color: t.ink; font.family: t.sans; font.pixelSize: t.fsTitle + 2; font.weight: Font.DemiBold
                    selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                    placeholderText: "Note name"; placeholderTextColor: t.ink4
                    background: Rectangle {
                        radius: t.r2
                        color: titleField.activeFocus ? t.raised : th.hovered ? Qt.alpha(t.ink, .04) : "transparent"
                        border.width: titleField.activeFocus ? 1 : 0; border.color: Qt.alpha(t.accent, .55)
                        Behavior on color { ColorAnimation { duration: t.fast } }
                    }
                    HoverHandler { id: th; cursorShape: Qt.IBeamCursor }
                    onAccepted: editor.focusEnd()
                    onEditingFinished: {
                        const v = text.trim()
                        if (nt.openName === "" || v === nt.openName) { text = nt.openName; return }
                        if (v === "") { text = nt.openName; return }
                        editor.flush()
                        const r = pim.renameNote(nt.openName, v)
                        if (r !== "") { nt.openName = r; text = r; win.refreshPim(); win.say("Renamed to “" + r + "”") }
                        else { text = nt.openName; win.say("!  Can't rename — a note with that name exists") }
                    }
                    Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && activeFocus) e.accepted = true }
                    Keys.onEscapePressed: { text = nt.openName; editor.focusEnd() }
                    UiTooltip { target: titleField; text: "Click to rename"; shown: th.hovered && !titleField.activeFocus }
                }
                Row {
                    id: eacts
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 2
                    UiIconButton { icon: "trash-2"; tip: "Move to trash"; tint: hovered ? t.danger : t.ink2
                                   onClicked: { const n = nt.openName; editor.flush(); editor.setText(""); nt.openName = ""
                                                pim.trashNote(n); win.refreshPim(); win.say("Note moved to trash") } }
                }
            }
            Rectangle { visible: nt.openName !== ""; anchors { left: parent.left; right: parent.right; top: ehead.bottom; topMargin: 8; leftMargin: 20; rightMargin: 20 }
                        height: 1; color: t.line }

            PlannerEditor {
                id: editor
                visible: nt.openName !== ""
                anchors { left: parent.left; right: parent.right; top: ehead.bottom; topMargin: 18; bottom: foot.top; bottomMargin: 4 }
                placeholder: "Start writing — markdown works: # heading, - list, - [ ] todo, **bold**, `code`"
                onSave: (s) => { if (nt.openName !== "") pim.writeNote(nt.openName, s) }
            }

            Item {
                id: foot
                visible: nt.openName !== ""
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 20; rightMargin: 16 }
                height: 36
                Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: t.line }
                Text {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    readonly property int w: S.words(editor.text)
                    text: w + (w === 1 ? " word" : " words") + "  ·  " + editor.text.length + " chars  ·  " + Math.max(1, Math.round(w / 220)) + " min read"
                    color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    UiIcon { name: editor.dirty ? "loader-circle" : "check"; size: 13; color: editor.dirty ? t.ink3 : t.success; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: editor.dirty ? "Saving…" : "Saved"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                }
            }

            UiEmpty {
                visible: nt.openName === ""
                anchors.centerIn: parent
                icon: "file-text"; text: noteModel.count ? "Pick a note to read or edit" : "Your notes live here"
                hint: "Everything saves as you type. Ctrl N starts a new note."
                actionText: "New note"
                onAction: nt.newItem()
            }
        }
    }
}
