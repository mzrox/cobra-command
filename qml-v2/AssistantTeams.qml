// Teams drawer: make teams of models with their own jobs (planner, architect, coder, tester…), run by a head.
// Slides in from the right like the Brain drawer. Edits save on their own (debounced).
import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Effects

FocusScope {
    id: tz
    property var page
    property bool open: false
    property var list: []
    property string cur: ""
    property var team: null
    property var tools: []
    readonly property var heads: JSON.parse(ai.headChoices())
    signal closeRequested()

    function reload(keep) {
        list = JSON.parse(ai.teams())
        tools = JSON.parse(ai.teamTools())
        if (!keep || !list.some(x => x.id === cur)) cur = list.length ? list[list.length - 1].id : ""
        team = cur ? JSON.parse(JSON.stringify(list.find(x => x.id === cur))) : null
    }
    function pick(id) { flush(); cur = id; team = JSON.parse(JSON.stringify(list.find(x => x.id === id))) }
    function touch() { saver.restart() }                   // text edits: mutate in place, save soon (keeps focus)
    function rebuild() { team = Object.assign({}, team); saver.restart() }   // structural edits: redraw
    function flush() {
        if (saver.running) { saver.stop(); save() }
    }
    function save() {
        if (!team) return
        ai.saveTeam(JSON.stringify(team))
        const i = list.findIndex(x => x.id === team.id)
        if (i >= 0) { const l = list.slice(); l[i] = JSON.parse(JSON.stringify(team)); list = l }
    }
    Timer { id: saver; interval: 600; onTriggered: tz.save() }

    onOpenChanged: if (open) { reload(true); Qt.callLater(() => panel.forceActiveFocus()) } else flush()
    visible: open || panel.x < width
    Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && tz.open) e.accepted = true }
    Keys.onEscapePressed: tz.closeRequested()

    Rectangle {
        anchors.fill: parent; radius: t.r4
        color: "black"; opacity: tz.open ? 0.35 : 0
        Behavior on opacity { NumberAnimation { duration: t.slow } }
        MouseArea { anchors.fill: parent; enabled: tz.open; onClicked: tz.closeRequested() }
    }

    Item {
        id: panel
        focus: true
        width: Math.min(640, tz.width - 48)
        anchors { top: parent.top; bottom: parent.bottom; margins: 10 }
        x: tz.open ? tz.width - width - 10 : tz.width + 40
        Behavior on x { enabled: !cfg.reduceMotion; NumberAnimation { duration: t.slow + 60; easing.type: Easing.OutQuart } }
        RectangularShadow { anchors.fill: bg; radius: bg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
        Rectangle { id: bg; anchors.fill: parent; radius: t.r4; color: t.overlay; border.width: 1; border.color: t.lineStrong }
        MouseArea { anchors.fill: parent }

        // header
        Item {
            id: head
            x: 24; y: 18; width: parent.width - 48; height: 48
            Rectangle {
                id: hi; width: 36; height: 36; radius: t.r3; color: Qt.alpha(t.accent, .14)
                anchors.verticalCenter: parent.verticalCenter
                UiIcon { anchors.centerIn: parent; name: "users"; size: 18; color: t.accent }
            }
            Column {
                anchors { left: hi.right; leftMargin: 12; right: closeB.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 2
                Text { text: "Teams"; color: t.ink; font.family: t.sans; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold }
                Text { width: parent.width; elide: Text.ElideRight; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall
                       text: "Models with their own jobs, run by a head. Pick a team in a chat to put it to work." }
            }
            UiIconButton { id: closeB; icon: "x"; tip: "Close (Esc)"; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                           onClicked: tz.closeRequested() }
        }

        // team switcher
        Flow {
            id: tabs
            x: 24; width: parent.width - 48
            anchors.top: head.bottom; anchors.topMargin: 14
            spacing: 6
            Repeater {
                model: tz.list
                UiButton { required property var modelData; size: "sm"; text: modelData.name; icon: "users"
                           checked: modelData.id === tz.cur; onClicked: tz.pick(modelData.id) }
            }
            UiButton { size: "sm"; variant: "ghost"; icon: "plus"; text: "New software team"
                       onClicked: { tz.flush(); tz.cur = ai.newTeam("software"); tz.reload(true) } }
            UiButton { size: "sm"; variant: "ghost"; icon: "plus"; text: "New blank team"
                       onClicked: { tz.flush(); tz.cur = ai.newTeam("blank"); tz.reload(true) } }
        }
        Rectangle { id: sep; x: 24; width: parent.width - 48; height: 1; color: t.line; anchors.top: tabs.bottom; anchors.topMargin: 14 }

        UiEmpty {
            visible: !tz.team
            anchors { top: sep.bottom; topMargin: 48; horizontalCenter: parent.horizontalCenter }
            icon: "users"; text: "No teams yet"
            hint: "Start with the Software team: a planner, architect, coder, tester and quality check, run by a head."
            actionText: "Make the Software team"
            onAction: { tz.cur = ai.newTeam("software"); tz.reload(true) }
        }

        Flickable {
            id: fl
            visible: !!tz.team
            anchors { top: sep.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 10 }
            clip: true
            contentHeight: body.height + 40
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: UiScrollBar {}
            Column {
                id: body
                x: 24; y: 16; width: fl.width - 48
                spacing: 12

                // team fields
                Grid {
                    width: parent.width; columns: 2; columnSpacing: 12; rowSpacing: 10
                    readonly property real cw: (width - columnSpacing) / 2
                    Column {
                        width: parent.cw; spacing: 6
                        Lab { text: "Team name" }
                        UiInput { width: parent.width; clearable: false; text: tz.team ? tz.team.name : ""
                                  onTextChanged: if (tz.team && text !== tz.team.name) { tz.team.name = text; tz.touch() } }
                    }
                    Column {
                        width: parent.cw; spacing: 6
                        Lab { text: "Head (manages the team)" }
                        SettingsPicker { width: parent.width; value: tz.team ? tz.team.head : ""; allowSame: true
                                         sameLabel: "Head model from Settings"; pageActive: tz.open
                                         models: tz.heads.concat(tz.page.modelList)
                                         onChose: (n) => { tz.team.head = n; tz.rebuild() } }
                    }
                    Column {
                        width: parent.cw; spacing: 6
                        Lab { text: "Workspace folder" }
                        UiInput { width: parent.width; clearable: false; text: tz.team ? tz.team.workspace : ""
                                  onTextChanged: if (tz.team && text !== tz.team.workspace) { tz.team.workspace = text; tz.touch() } }
                    }
                    Column {
                        width: parent.cw; spacing: 6
                        Lab { text: "Head's steps per task" }
                        UiSegmented { model: [["12", "12"], ["24", "24"], ["40", "40"]]
                                      current: tz.team ? String(tz.team.rounds >= 40 ? 40 : tz.team.rounds >= 24 ? 24 : 12) : "24"
                                      onPicked: (k) => { tz.team.rounds = parseInt(k); tz.rebuild() } }
                    }
                }

                Item { width: 1; height: 4 }
                Row {
                    spacing: 8
                    Text { text: "Members"; color: t.ink; font.family: t.sans; font.pixelSize: t.fsHeading; font.weight: Font.DemiBold }
                    Text { text: tz.team ? tz.team.members.length : ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall
                           anchors.baseline: parent.children[0].baseline }
                }

                Repeater {
                    model: tz.team ? tz.team.members : []
                    Rectangle {
                        id: card
                        required property var modelData
                        required property int index
                        width: body.width; height: mc.height + 28
                        radius: t.r3; color: t.raised; border.width: 1; border.color: t.line
                        Column {
                            id: mc
                            x: 14; y: 14; width: parent.width - 28
                            spacing: 10
                            Row {
                                width: parent.width; spacing: 8
                                Rectangle {
                                    width: 32; height: 32; radius: 16; color: Qt.alpha(t.accent, .14)
                                    Text { anchors.centerIn: parent; text: (card.modelData.name || "?").charAt(0).toUpperCase()
                                           color: t.accent; font.family: t.sans; font.pixelSize: t.fsBody; font.weight: Font.DemiBold }
                                }
                                UiInput { width: 150; clearable: false; placeholder: "Name"; text: card.modelData.name
                                          onTextChanged: if (text !== tz.team.members[card.index].name) { tz.team.members[card.index].name = text; tz.touch() } }
                                SettingsPicker { width: parent.width - 32 - 150 - 32 - 24; value: card.modelData.model; allowSame: true
                                                 sameLabel: "Same as team head"; pageActive: tz.open
                                                 models: tz.heads.concat(tz.page.modelList)
                                                 onChose: (n) => { tz.team.members[card.index].model = n; tz.rebuild() } }
                                UiIconButton { icon: "trash-2"; tip: "Remove " + card.modelData.name
                                               onClicked: { tz.team.members.splice(card.index, 1); tz.rebuild() } }
                            }
                            Column {
                                width: parent.width; spacing: 6
                                Lab { text: "Job"; hint: "what this member does and delivers" }
                                Area { width: parent.width; height: 84; text: card.modelData.role
                                       placeholder: "e.g. Write tests for the code, run them, and report failures with exact errors."
                                       onEdited: (s) => { tz.team.members[card.index].role = s; tz.touch() } }
                            }
                            Column {
                                width: parent.width; spacing: 6
                                Lab { text: "Tools"; hint: "what it may use" }
                                Flow {
                                    width: parent.width; spacing: 6
                                    Repeater {
                                        model: tz.tools
                                        Rectangle {
                                            required property var modelData
                                            readonly property bool on: card.modelData.tools.indexOf(modelData.name) >= 0
                                            height: 26; radius: 13; width: tl.implicitWidth + 22
                                            color: on ? Qt.alpha(t.accent, th.hovered ? .26 : .18) : th.hovered ? Qt.alpha(t.ink, .10) : Qt.alpha(t.ink, .05)
                                            border.width: 1; border.color: on ? Qt.alpha(t.accent, .45) : "transparent"
                                            Behavior on color { ColorAnimation { duration: t.fast } }
                                            Text { id: tl; anchors.centerIn: parent; text: modelData.name.replace("_", " ")
                                                   color: parent.on ? t.ink : t.ink2; font.family: t.sans; font.pixelSize: t.fsSmall }
                                            HoverHandler { id: th; cursorShape: Qt.PointingHandCursor }
                                            UiTooltip { shown: th.hovered; text: modelData.desc }
                                            MouseArea { anchors.fill: parent; onClicked: {
                                                const m = tz.team.members[card.index], i = m.tools.indexOf(modelData.name)
                                                if (i >= 0) m.tools.splice(i, 1); else m.tools.push(modelData.name)
                                                tz.rebuild() } }
                                        }
                                    }
                                }
                            }
                            Row {
                                spacing: 10
                                Lab { text: "Steps per job"; anchors.verticalCenter: parent.verticalCenter }
                                UiSegmented { model: [["6", "6"], ["10", "10"], ["16", "16"], ["24", "24"]]
                                              current: String(card.modelData.steps >= 24 ? 24 : card.modelData.steps >= 16 ? 16 : card.modelData.steps >= 10 ? 10 : 6)
                                              onPicked: (k) => { tz.team.members[card.index].steps = parseInt(k); tz.rebuild() } }
                            }
                        }
                    }
                }

                Row {
                    spacing: 8
                    UiButton { icon: "user-plus"; text: "Add member"
                               onClicked: { tz.team.members.push(JSON.parse(ai.newMember())); tz.rebuild() } }
                    UiButton { icon: "message-square"; text: "Use in this chat"; variant: "primary"
                               onClicked: { tz.flush(); tz.page.setTeam(tz.team.id); tz.closeRequested() } }
                }
                Item { width: 1; height: 6 }
                Rectangle { width: parent.width; height: 1; color: t.line }
                Row {
                    width: parent.width; spacing: 12
                    Text { width: parent.width - delB.width - 12; wrapMode: Text.Wrap; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall
                           anchors.verticalCenter: parent.verticalCenter
                           text: "Local models are free but slow here (about a minute per step). Claude is fast but sends the work to the cloud." }
                    UiButton { id: delB; variant: "danger"; confirm: true; icon: "trash-2"; text: "Delete team"
                               onClicked: { const id = tz.team.id; saver.stop(); ai.deleteTeam(id); if (tz.page.team === id) tz.page.setTeam(""); tz.reload(false) } }
                }
            }
        }
    }

    component Lab: Row {
        property string text
        property string hint: ""
        spacing: 8
        Text { text: parent.text; color: t.ink2; font.family: t.sans; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
        Text { text: parent.hint; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; anchors.baseline: parent.children[0].baseline }
    }
    component Area: Rectangle {
        id: ar
        property string text: ""
        property string placeholder: ""
        signal edited(string s)
        radius: t.r3
        color: ta.activeFocus ? Qt.lighter(t.overlay, 1.25) : Qt.lighter(t.overlay, 1.12)
        border.width: 1; border.color: ta.activeFocus ? Qt.alpha(t.accent, .55) : t.line
        Behavior on border.color { ColorAnimation { duration: t.fast } }
        HoverHandler { cursorShape: Qt.IBeamCursor }
        C.ScrollView {
            anchors { fill: parent; margins: 2 }
            C.ScrollBar.vertical: UiScrollBar {}
            C.TextArea {
                id: ta
                text: ar.text
                background: null; wrapMode: C.TextArea.Wrap; padding: 10
                color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody
                placeholderText: ar.placeholder; placeholderTextColor: t.ink3
                selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                onTextChanged: if (activeFocus) ar.edited(text)
            }
        }
    }
}
