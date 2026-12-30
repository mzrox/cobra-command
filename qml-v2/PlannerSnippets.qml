// Planner › Snippets (text expander): list (most used first) + editor. {date} {time} {clipboard} are filled in on copy/paste.
// Autosave 700 ms; flush on switch / hide. Copy expands variables (same path as the command bar's “s name”).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "PlannerSync.js" as S

Item {
    id: sn
    property var page: null
    property bool active: false
    property string openId: ""
    property string raw: ""
    property var all: []
    property var byId: ({})

    function flush() { ed.flush() }
    function focusMain() { if (openId !== "") ed.focusEnd(); else fq.focusInput() }
    function newItem() {
        ed.flush()
        const id = pim.addSnippet("New snippet", "")
        reload(); open(id)
        nameField.forceActiveFocus(); nameField.selectAll()
    }
    function open(id) {
        if (id === openId) return
        ed.flush()
        openId = id
        const x = byId[id]
        nameField.text = x ? x.name : ""
        ed.setText(x ? x.text : "")
    }
    function save(text) { if (openId !== "") pim.updateSnippet(openId, nameField.text, text) }
    function copy() {
        ed.flush()
        const x = byId[openId]
        if (!x) return
        search.runMode(JSON.stringify({key: "snip:" + x.id, action: {type: "snippet", id: x.id, text: ed.text}}), "")
    }

    ListModel { id: snipModel }
    function filter() {
        const q = fq.text.trim().toLowerCase()
        const arr = all.filter(x => q === "" || x.name.toLowerCase().includes(q) || x.text.toLowerCase().includes(q))
        S.sync(snipModel, arr.map(x => ({sid: x.id, name: x.name, preview: (x.text.split("\n").find(l => l.trim() !== "") || "").trim(), uses: x.uses || 0})), "sid")
    }
    function reload() {
        const j = pim.snippets()
        if (j === raw) return
        raw = j
        const arr = JSON.parse(j), by = {}
        for (const x of arr) by[x.id] = x
        all = arr; byId = by
        filter()
        if (openId !== "" && !by[openId]) { ed.setText(""); openId = ""; nameField.text = "" }
    }
    function indexOf(id) { for (let i = 0; i < snipModel.count; i++) if (snipModel.get(i).sid === id) return i; return -1 }
    function step(d) {
        if (snipModel.count === 0) return
        const i = Math.max(0, Math.min(snipModel.count - 1, indexOf(openId) + d))
        open(snipModel.get(i).sid); list.positionViewAtIndex(i, ListView.Contain)
    }
    onActiveChanged: if (active) { reload(); if (openId === "" && snipModel.count) open(snipModel.get(0).sid) }
    Component.onCompleted: reload()
    Connections { target: pim; enabled: sn.active; function onChanged() { sn.reload() } }

    RowLayout {
        anchors.fill: parent
        spacing: 20

        // ════ list ════
        Item {
            Layout.preferredWidth: Math.max(230, Math.min(300, sn.width * 0.3)); Layout.fillHeight: true
            UiInput {
                id: fq
                width: parent.width; icon: "search"; placeholder: "Search snippets"
                onTextChanged: sn.filter()
                onAccepted: { if (snipModel.count) { if (sn.indexOf(sn.openId) < 0) sn.open(snipModel.get(0).sid); ed.focusEnd() } }
                Keys.onDownPressed: sn.step(1)
                Keys.onUpPressed: sn.step(-1)
            }
            ListView {
                id: list
                anchors { left: parent.left; right: parent.right; top: fq.bottom; topMargin: 10; bottom: parent.bottom }
                clip: true; spacing: 2
                model: snipModel
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                C.ScrollBar.vertical: UiScrollBar {}
                delegate: UiRow {
                    required property string sid
                    required property string name
                    required property string preview
                    required property int uses
                    width: list.width - 8
                    title: name; subtitle: preview || "Empty"
                    meta: uses > 0 ? uses + "×" : ""
                    selected: sid === sn.openId
                    onClicked: sn.open(sid)
                    onDoubleClicked: { sn.open(sid); ed.focusEnd() }
                }
                UiEmpty {
                    visible: list.count === 0
                    anchors.centerIn: parent
                    icon: fq.text.trim() === "" ? "text-quote" : "search"
                    text: fq.text.trim() === "" ? "No snippets yet" : "No matching snippets"
                    hint: fq.text.trim() === "" ? "Snippets are text you paste often. Make one here, or type “s+ name: text” in the command bar; find them with “s name”." : ""
                    actionText: fq.text.trim() === "" ? "New snippet" : ""
                    onAction: sn.newItem()
                }
            }
        }

        // ════ editor ════
        Rectangle {
            Layout.fillWidth: true; Layout.fillHeight: true
            radius: t.r3; color: Qt.alpha(t.ink, .018)

            Item {
                id: ehead
                visible: sn.openId !== ""
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 10; rightMargin: 12; topMargin: 10 }
                height: 40
                C.TextField {
                    id: nameField
                    anchors { left: parent.left; right: eacts.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    height: 36
                    leftPadding: 10; rightPadding: 10
                    color: t.ink; font.family: t.sans; font.pixelSize: t.fsTitle + 2; font.weight: Font.DemiBold
                    selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                    placeholderText: "Snippet name — find it with “s name”"; placeholderTextColor: t.ink4
                    background: Rectangle {
                        radius: t.r2
                        color: nameField.activeFocus ? t.raised : nh.hovered ? Qt.alpha(t.ink, .04) : "transparent"
                        border.width: nameField.activeFocus ? 1 : 0; border.color: Qt.alpha(t.accent, .55)
                        Behavior on color { ColorAnimation { duration: t.fast } }
                    }
                    HoverHandler { id: nh; cursorShape: Qt.IBeamCursor }
                    onTextEdited: ed.touch()
                    onAccepted: ed.focusEnd()
                }
                Row {
                    id: eacts
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    UiButton { text: "Copy"; icon: "copy"; size: "sm"; enabled: ed.text !== ""; onClicked: sn.copy() }
                    UiButton { text: "Delete"; icon: "trash-2"; size: "sm"; variant: "danger"; confirm: true
                               onClicked: { const id = sn.openId; ed.setText(""); sn.openId = ""; nameField.text = ""
                                            pim.deleteSnippet(id); sn.reload(); win.say("Snippet deleted") } }
                }
            }

            Row {                                          // variables
                id: vars
                visible: sn.openId !== ""
                anchors { left: parent.left; leftMargin: 20; top: ehead.bottom; topMargin: 12 }
                spacing: 6
                Text { text: "Insert"; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter; rightPadding: 4 }
                Repeater {
                    model: [["{date}", "today, e.g. " + Qt.formatDate(new Date(), "yyyy-MM-dd")], ["{time}", "now, e.g. " + Qt.formatTime(new Date(), "HH:mm")],
                            ["{clipboard}", "what's on the clipboard when you copy"]]
                    Rectangle {
                        id: vc
                        required property var modelData
                        width: vt.implicitWidth + 16; height: 24; radius: t.r1
                        color: vm.pressed ? Qt.alpha(t.ink, .14) : vh.hovered ? Qt.alpha(t.ink, .10) : Qt.alpha(t.ink, .06)
                        border.width: 1; border.color: t.line
                        Behavior on color { ColorAnimation { duration: t.fast } }
                        Text { id: vt; anchors.centerIn: parent; text: vc.modelData[0]; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall }
                        HoverHandler { id: vh; cursorShape: Qt.PointingHandCursor }
                        MouseArea { id: vm; anchors.fill: parent; onClicked: ed.insert(vc.modelData[0]) }
                        UiTooltip { target: vc; text: vc.modelData[1]; shown: vh.hovered }
                    }
                }
            }
            Text {
                visible: sn.openId !== "" && !!sn.byId[sn.openId]
                anchors { right: parent.right; rightMargin: 20; verticalCenter: vars.verticalCenter }
                readonly property int u: sn.byId[sn.openId] ? sn.byId[sn.openId].uses : 0
                text: u > 0 ? "used " + u + "×" : "not used yet"
                color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }
            }

            Rectangle {                                    // code surface
                visible: sn.openId !== ""
                anchors { left: parent.left; right: parent.right; top: vars.bottom; topMargin: 12; bottom: foot.top; leftMargin: 16; rightMargin: 16; bottomMargin: 4 }
                radius: t.r3; color: Qt.alpha(t.ink, .025)
                border.width: 1; border.color: ed.area.activeFocus ? Qt.alpha(t.accent, .45) : t.line
                Behavior on border.color { ColorAnimation { duration: t.fast } }
                PlannerEditor {
                    id: ed
                    anchors.fill: parent; anchors.topMargin: 8; anchors.margins: 1
                    mono: true; highlight: false; measure: 4000
                    placeholder: "The text to paste…\n\n{date} {time} {clipboard} are filled in when you copy it."
                    onSave: (s) => sn.save(s)
                }
            }

            Item {
                id: foot
                visible: sn.openId !== ""
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 20; rightMargin: 20 }
                height: 36
                Text {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    readonly property int lines: ed.text === "" ? 0 : ed.text.split("\n").length
                    text: ed.text.length + " chars  ·  " + lines + (lines === 1 ? " line" : " lines") + "  ·  copy with “s " + (nameField.text || "name") + "”"
                    color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }
                    elide: Text.ElideRight; width: parent.width - saved.width - 16
                }
                Row {
                    id: saved
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    UiIcon { name: ed.dirty ? "loader-circle" : "check"; size: 13; color: ed.dirty ? t.ink3 : t.success; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: ed.dirty ? "Saving…" : "Saved"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                }
            }

            UiEmpty {
                visible: sn.openId === ""
                anchors.centerIn: parent
                icon: "text-quote"; text: snipModel.count ? "Pick a snippet to edit" : "Text you paste often, one keystroke away"
                hint: "{date} {time} {clipboard} are filled in when you copy. Find any snippet from the command bar with “s name”."
                actionText: "New snippet"
                onAction: sn.newItem()
            }
        }
    }
}
