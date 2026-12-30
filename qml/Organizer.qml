// Organizer: Planner (tasks · reminders · snippets · notes, shared hud-pim data) · Journal · Habits.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Item {
    id: org
    property string page: "planner"                                // planner | journal | habits
    readonly property bool active: win.view === "organize" && win.visible && !win.searching
    property string openNoteName: ""
    readonly property bool noteOpen: openNoteName !== "" && page === "planner"
    function flush() { editor.flush(); snipEd.flush(); journalView.flush() }
    onPageChanged: flush()
    Connections { target: journal; function onOpenRequest(p) { org.page = p } }
    function openNote(name) { editor.flush(); page = "planner"; openNoteName = name }
    function newNote() { editor.flush(); page = "planner"; openNoteName = pim.newNote() }
    function closeNote() { editor.flush(); openNoteName = "" }
    // in-place models: refreshes keep scroll position, hover and any half-typed task title
    ListModel { id: taskModel }
    ListModel { id: remModel }
    ListModel { id: noteModel }
    ListModel { id: snipModel }
    function syncTasks() {
        MS.sync(taskModel, win.taskList.map(t => ({tid: t.id, title: t.title, done: !!t.done, prio: t.prio || "", project: t.project || "",
                                                   section: t.section || "", when: t.when || ""})), "tid")
    }
    function syncRems() { MS.sync(remModel, win.remUp.map(r => ({rid: r.id, title: r.title, when: r.when || "", remain: r.left || ""})), "rid") }
    function syncNotes() { MS.sync(noteModel, win.noteList.map(n => ({name: n.name, snippet: n.snippet || "", ago: n.ago || ""})), "name") }
    Connections {
        target: win
        function onTaskListChanged() { org.syncTasks() }
        function onRemUpChanged() { org.syncRems() }
        function onNoteListChanged() { org.syncNotes() }
    }
    // snippets: own refresh (pim.changed), skipped when the JSON is unchanged
    property string openSnip: ""
    property string snipRaw: ""
    property var snipById: ({})
    function syncSnips() {
        const j = pim.snippets()
        if (j === snipRaw) return
        snipRaw = j
        const arr = JSON.parse(j), by = {}
        for (const x of arr) by[x.id] = x
        snipById = by
        MS.sync(snipModel, arr.map(x => ({sid: x.id, name: x.name, preview: (x.text.split("\n").find(l => l.trim() !== "") || "").trim(), uses: x.uses || 0})), "sid")
        if (openSnip !== "" && !by[openSnip]) openSnip = ""
    }
    function openSnippet(id) { snipEd.flush(); openSnip = id }
    function newSnippet() { snipEd.flush(); const id = pim.addSnippet("New snippet", ""); syncSnips(); openSnip = id; snipName.forceActiveFocus(); snipName.selectAll() }
    function closeSnippet() { snipEd.flush(); openSnip = ""; syncSnips() }
    Connections { target: pim; function onChanged() { org.syncSnips() } }
    Component.onCompleted: { syncTasks(); syncRems(); syncNotes(); syncSnips(); if (journal.devStart() !== "") page = journal.devStart() }
    function sectionLabel(s) {
        return ({overdue: "OVERDUE", today: "TODAY", upcoming: "UPCOMING", someday: "SOMEDAY", done: "DONE TODAY"})[s]
    }

    // ── sub-tabs: Planner · Journal · Habits ─────────────────────────────
    Segmented {
        id: subTabs
        anchors { left: parent.left; top: parent.top }
        model: [["planner", "PLANNER", "○"], ["journal", "JOURNAL", "✎"], ["habits", "HABITS", "◎"]]
        current: org.page
        onPicked: (k) => org.page = k
    }

    JournalView {
        id: journalView
        anchors { left: parent.left; right: parent.right; top: subTabs.bottom; bottom: parent.bottom; topMargin: 12 }
        visible: org.page === "journal"
        active: org.active && org.page === "journal"
    }
    JournalHabits {
        anchors { left: parent.left; right: parent.right; top: subTabs.bottom; bottom: parent.bottom; topMargin: 12 }
        visible: org.page === "habits"
        active: org.active && org.page === "habits"
    }

    // ── columns ─────────────────────────────────────────────────────────
    RowLayout {
        anchors { left: parent.left; right: parent.right; top: subTabs.bottom; bottom: parent.bottom; topMargin: 12 }
        visible: org.page === "planner"
        spacing: 14

        // ════ TASKS ════
        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 10
            label: "TASKS"; glyph: "○"; count: win.st.open

            ListView {
                id: taskView
                anchors.fill: parent
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                model: taskModel
                section.property: "section"
                section.delegate: Item {
                    required property string section
                    width: ListView.view.width; height: 34
                    Text {
                        anchors { left: parent.left; leftMargin: 6; bottom: parent.bottom; bottomMargin: 7 }
                        text: org.sectionLabel(section)
                        color: section === "overdue" ? c.red : section === "today" ? c.amber : c.muted
                        font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 2
                    }
                }
                ScrollBar.vertical: ThinBar {}
                delegate: Rectangle {
                    id: row
                    required property string tid
                    required property string title
                    required property bool done
                    required property string prio
                    required property string project
                    required property string section
                    required property string when
                    width: taskView.width - (taskView.ScrollBar.vertical.visible ? 12 : 0); height: 38; radius: 10
                    color: rowMa_hh.hovered || titleIn.activeFocus ? c.raised : "transparent"
                    Behavior on color { ColorAnimation { duration: 80 } }
                    HoverHandler { id: rowMa_hh }
                    MouseArea { id: rowMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }

                    Rectangle {                                    // check ring
                        id: ring
                        anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                        width: 18; height: 18; radius: 9
                        color: row.done ? c.cyan : ringMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35) : ringMa_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.12) : "transparent"
                        border.width: 1.5
                        border.color: row.done ? c.cyan : ringMa_hh.hovered ? c.cyan : row.prio === "high" ? c.red : c.faint
                        scale: ringMa.pressed ? 0.85 : 1
                        Behavior on color { ColorAnimation { duration: 80 } }
                        Behavior on border.color { ColorAnimation { duration: 80 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }
                        Text { anchors.centerIn: parent; text: "✓"; visible: row.done; color: "#03141a"; font.pixelSize: 11; font.bold: true }
                        HoverHandler { id: ringMa_hh }
                        MouseArea { id: ringMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: pim.toggleTask(row.tid) }
                    }
                    TextInput {
                        id: titleIn
                        anchors { left: ring.right; leftMargin: 12; right: meta.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: row.title
                        clip: true
                        color: row.done ? c.faint : c.ice
                        font.family: c.sans; font.pixelSize: 14; font.strikeout: row.done
                        selectionColor: c.cyan; selectedTextColor: "#03141a"
                        selectByMouse: true
                        autoScroll: activeFocus
                        onEditingFinished: if (text !== row.title) pim.renameTask(row.tid, text)
                    }
                    Row {
                        id: meta
                        anchors { right: del.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        Chip { visible: row.project !== ""; text: "+" + row.project; tint: c.muted }
                        Chip { visible: row.when !== "" && !row.done; text: row.when
                               tint: row.section === "overdue" ? c.red : row.section === "today" ? c.amber : c.cyan }
                    }
                    Text {
                        id: del
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: "✕"; font.pixelSize: 11
                        color: delMa_hh.hovered ? c.red : c.faint
                        opacity: rowMa_hh.hovered || delMa_hh.hovered ? 1 : 0
                        scale: delMa.pressed ? 0.8 : 1
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                        Behavior on color { ColorAnimation { duration: 70 } }
                        HoverHandler { id: delMa_hh }
                        MouseArea { id: delMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    enabled: parent.opacity > 0; onClicked: pim.deleteTask(row.tid) }
                    }
                }
                Empty { visible: taskView.count === 0; text: "nothing to do\ntype a task in the bar above and press Enter" }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 7
            spacing: 14

            // ════ REMINDERS ════
            Panel {
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 5
                label: "REMINDERS"; glyph: "◷"; count: win.st.rems

                Flickable {
                    anchors.fill: parent
                    clip: true
                    contentHeight: remCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                    ScrollBar.vertical: ThinBar {}
                    Column {
                        id: remCol
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: remModel
                            Rectangle {
                                id: rcard
                                required property string rid
                                required property string title
                                required property string when
                                required property string remain
                                required property int index
                                width: remCol.width; height: 62; radius: 12
                                color: rMa_hh.hovered ? Qt.lighter(c.raised, 1.25) : c.raised
                                border.width: 1
                                border.color: index === 0 ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35) : rMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.12) : c.line
                                Behavior on color { ColorAnimation { duration: 70 } }
                                Behavior on border.color { ColorAnimation { duration: 70 } }
                                HoverHandler { id: rMa_hh }
                                MouseArea { id: rMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                Rectangle {                         // accent rail
                                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                    width: 3; height: 30; radius: 1.5
                                    color: rcard.index === 0 ? c.cyan : c.faint
                                }
                                Column {
                                    anchors { left: parent.left; leftMargin: 24; right: rdel.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    spacing: 5
                                    Text { width: parent.width; text: rcard.title; color: c.ice; elide: Text.ElideRight
                                           font.family: c.sans; font.pixelSize: 14; font.weight: Font.Medium }
                                    Row {
                                        spacing: 8
                                        Text { text: rcard.when; color: c.soft; font.family: c.mono; font.pixelSize: 12 }
                                        Text { text: "·  " + rcard.remain; color: rcard.index === 0 ? c.cyan : c.muted; font.family: c.mono; font.pixelSize: 12 }
                                    }
                                }
                                Text {
                                    id: rdel
                                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                                    text: "✕"; font.pixelSize: 11
                                    color: rdMa_hh.hovered ? c.red : c.faint
                                    opacity: rMa_hh.hovered || rdMa_hh.hovered ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 110 } }
                                    HoverHandler { id: rdMa_hh }
                                    MouseArea { id: rdMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                enabled: parent.opacity > 0; onClicked: pim.deleteReminder(rcard.rid) }
                                }
                            }
                        }
                        Item { width: 1; height: 10; visible: win.remPast.length > 0 }
                        Text { visible: win.remPast.length > 0; text: "EARLIER"; color: c.muted; leftPadding: 6
                               font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 2 }
                        Repeater {
                            model: win.remPast
                            Text {
                                required property var modelData
                                width: remCol.width; leftPadding: 6; elide: Text.ElideRight
                                text: "✓  " + modelData.title + "   " + modelData.when
                                color: c.faint; font.family: c.mono; font.pixelSize: 12
                            }
                        }
                    }
                    Empty { visible: win.remUp.length === 0 && win.remPast.length === 0; text: "no reminders\nr 10m tea  ·  r fri 14:00 standup" }
                }
            }

            // ════ SNIPPETS ════
            Panel {
                id: snipPanel
                objectName: "snipPanel"
                function openFirst() { if (snipModel.count) org.openSnippet(snipModel.get(0).sid) }   // dev/test hook
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 6
                label: org.openSnip === "" ? "SNIPPETS" : "SNIPPETS  /  EDIT"
                glyph: "❝"; count: org.openSnip === "" ? snipModel.count : -1
                action: org.openSnip === "" ? "+" : "←"
                actionTip: org.openSnip === "" ? "New snippet" : "Back (saved automatically)"
                onActionClicked: { if (org.openSnip === "") org.newSnippet(); else org.closeSnippet() }

                ListView {
                    id: snipView
                    anchors.fill: parent
                    visible: org.openSnip === ""
                    clip: true; spacing: 4
                    boundsBehavior: Flickable.StopAtBounds
                    flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                    model: snipModel
                    ScrollBar.vertical: ThinBar {}
                    displaced: Transition { NumberAnimation { properties: "x,y"; duration: 180; easing.type: Easing.OutCubic } }
                    delegate: Rectangle {
                        id: srow
                        required property string sid
                        required property string name
                        required property string preview
                        required property int uses
                        width: snipView.width - (snipView.ScrollBar.vertical.visible ? 12 : 0); height: preview ? 52 : 38; radius: 10
                        color: sMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.10) : sMa_hh.hovered ? c.raised : "transparent"
                        Behavior on color { ColorAnimation { duration: 70 } }
                        HoverHandler { id: sMa_hh }
                        MouseArea { id: sMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: org.openSnippet(srow.sid) }
                        Column {
                            anchors { left: parent.left; leftMargin: 12; right: suses.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 3
                            Text { width: parent.width; text: srow.name; color: c.ice; elide: Text.ElideRight; textFormat: Text.PlainText
                                   font.family: c.sans; font.pixelSize: 14; font.weight: Font.Medium }
                            Text { width: parent.width; visible: text !== ""; text: srow.preview; color: c.muted; elide: Text.ElideRight; textFormat: Text.PlainText
                                   font.family: c.mono; font.pixelSize: 11 }
                        }
                        Text { id: suses; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                               text: srow.uses > 0 ? srow.uses + "×" : ""; color: c.faint; font.family: c.mono; font.pixelSize: 11 }
                    }
                    Empty { visible: snipView.count === 0; text: "no snippets yet\n+ here, or  s+ name: text  in the bar" }
                }

                Item {                                             // editor
                    id: snipEd
                    anchors.fill: parent
                    visible: org.openSnip !== ""
                    property string loaded: ""
                    property bool dirty: false
                    function flush() {
                        if (dirty && loaded !== "") { pim.updateSnippet(loaded, snipName.text, snipText.text); dirty = false }
                    }
                    function touch() { dirty = true; snipSave.restart() }
                    Timer { id: snipSave; interval: 700; onTriggered: snipEd.flush() }
                    Connections {
                        target: org
                        function onOpenSnipChanged() {
                            snipEd.flush()
                            snipEd.loaded = org.openSnip
                            const x = org.snipById[org.openSnip]
                            if (x) { snipName.text = x.name; snipText.text = x.text; snipText.cursorPosition = snipText.text.length }
                        }
                    }

                    TextField {
                        id: snipName
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        height: 36
                        leftPadding: 12; rightPadding: 12
                        color: c.ice; font.family: c.sans; font.pixelSize: 14; font.weight: Font.Medium
                        placeholderText: "name — find it with  s name"; placeholderTextColor: c.faint
                        selectionColor: c.cyan; selectedTextColor: "#03141a"
                        background: Rectangle { radius: 9; color: c.base; border.width: 1
                                                border.color: snipName.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                                                Behavior on border.color { ColorAnimation { duration: 140 } } }
                        onTextEdited: snipEd.touch()
                        Keys.onReturnPressed: snipText.forceActiveFocus()
                    }
                    Rectangle {
                        id: snipBox
                        anchors { left: parent.left; right: parent.right; top: snipName.bottom; topMargin: 8; bottom: snipFoot.top; bottomMargin: 8 }
                        radius: 9; color: c.base; border.width: 1
                        border.color: snipText.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                        Behavior on border.color { ColorAnimation { duration: 140 } }
                        ScrollView {
                            anchors.fill: parent; anchors.margins: 1
                            clip: true
                            ScrollBar.vertical: ThinBar {}
                            Component.onCompleted: { contentItem.boundsBehavior = Flickable.StopAtBounds; contentItem.flickDeceleration = 2600 }
                            TextArea {
                                id: snipText
                                background: null
                                wrapMode: TextArea.Wrap
                                textFormat: TextEdit.PlainText
                                color: c.ice; font.family: c.mono; font.pixelSize: 13
                                placeholderText: "the text to paste…\n\n{date} {time} {clipboard} are filled in when you paste it"; placeholderTextColor: c.faint
                                selectionColor: c.cyan; selectedTextColor: "#03141a"
                                leftPadding: 11; rightPadding: 11; topPadding: 9; bottomPadding: 9
                                onTextChanged: if (activeFocus) snipEd.touch()
                            }
                        }
                    }
                    Item {
                        id: snipFoot
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 30
                        Text {
                            anchors { left: parent.left; leftMargin: 4; right: snipDel.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            text: "{date} {time} {clipboard}"
                            color: c.muted; font.family: c.mono; font.pixelSize: 11; elide: Text.ElideRight; textFormat: Text.PlainText
                        }
                        Btn {
                            id: snipDel
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: "Delete"; glyph: "✕"; danger: true; confirm: true; fontSize: 11
                            onClicked: { const id = snipEd.loaded; snipEd.dirty = false; org.openSnip = ""; pim.deleteSnippet(id); org.syncSnips(); win.say("snippet deleted") }
                        }
                    }
                }
            }
        }

        // ════ NOTES ════
        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 11
            label: org.openNoteName === "" ? "NOTES" : "NOTES  /  " + org.openNoteName.toUpperCase()
            glyph: "▤"; count: org.openNoteName === "" ? win.st.notes : -1
            action: org.openNoteName === "" ? "+" : "←"
            onActionClicked: { if (org.openNoteName === "") org.newNote(); else org.closeNote() }

            ListView {
                id: noteView
                anchors.fill: parent
                visible: org.openNoteName === ""
                clip: true; spacing: 6
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                model: noteModel
                ScrollBar.vertical: ThinBar {}
                delegate: Rectangle {
                    id: nrow
                    required property string name
                    required property string snippet
                    required property string ago
                    width: noteView.width - (noteView.ScrollBar.vertical.visible ? 12 : 0); height: snippet ? 58 : 40; radius: 10
                    color: nMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.10) : nMa_hh.hovered ? c.raised : "transparent"
                    Behavior on color { ColorAnimation { duration: 70 } }
                    HoverHandler { id: nMa_hh }
                    MouseArea { id: nMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: org.openNoteName = nrow.name }
                    Column {
                        anchors { left: parent.left; leftMargin: 12; right: nago.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Text { width: parent.width; text: nrow.name; color: c.ice; elide: Text.ElideRight
                               font.family: c.sans; font.pixelSize: 14; font.weight: Font.Medium }
                        Text { width: parent.width; visible: text !== ""; text: nrow.snippet; color: c.muted; elide: Text.ElideRight
                               font.family: c.sans; font.pixelSize: 12 }
                    }
                    Text { id: nago; anchors { right: ntrash.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                           text: nrow.ago; color: c.faint; font.family: c.mono; font.pixelSize: 11 }
                    Text {
                        id: ntrash
                        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        text: "✕"; font.pixelSize: 11
                        color: ntMa_hh.hovered ? c.red : c.faint
                        opacity: nMa_hh.hovered || ntMa_hh.hovered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                        HoverHandler { id: ntMa_hh }
                        MouseArea { id: ntMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    enabled: parent.opacity > 0; onClicked: pim.trashNote(nrow.name) }
                    }
                }
                Empty { visible: noteView.count === 0; text: "no notes yet\n+ or Ctrl N for a new one" }
            }

            ScrollView {
                anchors.fill: parent
                visible: org.openNoteName !== ""
                ScrollBar.vertical: ThinBar {}
                Component.onCompleted: { contentItem.boundsBehavior = Flickable.StopAtBounds; contentItem.flickDeceleration = 2600 }
                TextArea {
                    id: editor
                    property string loaded: ""
                    property bool dirty: false
                    function flush() { if (dirty && loaded !== "") { pim.writeNote(loaded, text); dirty = false } }
                    background: null
                    wrapMode: TextArea.Wrap
                    color: c.ice
                    font.family: c.mono; font.pixelSize: 14
                    selectionColor: c.cyan; selectedTextColor: "#03141a"
                    leftPadding: 10; rightPadding: 10; topPadding: 6
                    onTextChanged: if (activeFocus) { dirty = true; saveTimer.restart() }
                    Timer { id: saveTimer; interval: 700; onTriggered: editor.flush() }
                    Component.onCompleted: pim.highlight(editor.textDocument)
                    Connections {
                        target: org
                        function onOpenNoteNameChanged() {
                            editor.flush()
                            editor.loaded = org.openNoteName
                            if (org.openNoteName !== "") {
                                editor.text = pim.readNote(org.openNoteName)
                                editor.cursorPosition = editor.text.length
                                editor.forceActiveFocus()
                            }
                        }
                    }
                }
            }
        }
    }

}
