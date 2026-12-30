// Brain drawer (PIN-unlocked): slides over from the right on an overlay plane. Identity · Memories · Skills · Knowledge.
import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Effects

FocusScope {
    id: bz
    property var page
    property bool open: false
    property string tab: "identity"
    property bool teaching: false
    property string skillErr: ""
    signal closeRequested()
    readonly property var br: page.br

    function load() {
        nameIn.text = br.name || "COBRA"
        instr.text = br.instructions || ""
        aboutIn.text = br.about || ""
    }
    function flush() {                                     // save pending identity edits (no-ops when unchanged)
        if (!open && nameIn.text === "") return
        ai.setIdentity(nameIn.text, aboutIn.text)
        ai.setInstructions(instr.text)
    }
    onOpenChanged: if (open) { load(); teaching = false; Qt.callLater(() => panel.forceActiveFocus()) } else flush()
    onBrChanged: if (open && !nameIn.input.activeFocus && !instr.activeFocus_ && !aboutIn.activeFocus_) load()

    visible: open || panel.x < width
    Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && bz.open) e.accepted = true }
    Keys.onEscapePressed: bz.closeRequested()

    // scrim
    Rectangle {
        anchors.fill: parent; radius: t.r4
        color: "black"; opacity: bz.open ? 0.35 : 0
        Behavior on opacity { NumberAnimation { duration: t.slow } }
        MouseArea { anchors.fill: parent; enabled: bz.open; onClicked: bz.closeRequested() }
    }

    Item {
        id: panel
        focus: true
        width: Math.min(420, bz.width - 48)
        anchors { top: parent.top; bottom: parent.bottom; margins: 10 }
        x: bz.open ? bz.width - width - 10 : bz.width + 40
        Behavior on x { enabled: !cfg.reduceMotion; NumberAnimation { duration: t.slow + 60; easing.type: Easing.OutQuart } }
        RectangularShadow { anchors.fill: bg; radius: bg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
        Rectangle { id: bg; anchors.fill: parent; radius: t.r4; color: t.overlay; border.width: 1; border.color: t.lineStrong }
        MouseArea { anchors.fill: parent }                // swallow clicks so the scrim doesn't close it

        // header
        Item {
            id: head
            x: 20; y: 18; width: parent.width - 40; height: 44
            AssistantCore { id: hc; size: 32; anchors.verticalCenter: parent.verticalCenter; canAnimate: false }
            Column {
                anchors { left: hc.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 2
                Text { text: "Brain"; color: t.ink; font.family: t.sans; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold }
                Row {
                    spacing: 6
                    UiIcon { name: "lock-open"; size: 12; color: t.accent; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "unlocked · locks when you leave"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                           anchors.verticalCenter: parent.verticalCenter }
                }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 4
                UiButton { text: "Lock"; icon: "lock-keyhole"; variant: "ghost"; size: "sm"; onClicked: bz.closeRequested() }
                UiIconButton { icon: "x"; tip: "Close  (Esc)"; onClicked: bz.closeRequested() }
            }
        }
        UiSegmented {
            id: seg
            anchors { left: parent.left; leftMargin: 20; top: head.bottom; topMargin: 14 }
            model: [["identity", "Identity"], ["memories", "Memories"], ["skills", "Skills"], ["knowledge", "Files"]]
            current: bz.tab
            onPicked: (k) => bz.tab = k
        }

        Flickable {
            id: fl
            anchors { left: parent.left; right: parent.right; top: seg.bottom; bottom: parent.bottom; topMargin: 18; bottomMargin: 12 }
            contentHeight: pages.height + 16
            clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: UiScrollBar {}
            Item {
                id: pages
                x: 20; width: fl.width - 40
                height: bz.tab === "identity" ? idCol.height : bz.tab === "memories" ? memCol.height : bz.tab === "skills" ? skCol.height : knCol.height

                // ── identity ──
                Column {
                    id: idCol
                    visible: bz.tab === "identity"
                    width: parent.width; spacing: 8
                    Label { text: "Name"; hint: "what it answers to" }
                    UiInput { id: nameIn; width: parent.width; placeholder: "e.g. COBRA, Jarvis, Max"; clearable: false
                              input.onEditingFinished: ai.setIdentity(nameIn.text, aboutIn.text) }
                    Item { width: 1; height: 8 }
                    Label { text: "Personality"; hint: "how it talks to you" }
                    Area { id: instr; width: parent.width; height: 150; placeholder: "Tone, rules, what to avoid…"
                           onLeave: ai.setInstructions(text) }
                    Item { width: 1; height: 8 }
                    Label { text: "About you"; hint: "anything it should always know" }
                    Area { id: aboutIn; width: parent.width; height: 110; placeholder: "Who you are, what you do, your goals, people in your life…"
                           onLeave: ai.setIdentity(nameIn.text, text) }
                    Text { width: parent.width; topPadding: 6; wrapMode: Text.Wrap; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall
                           text: "Saved when you leave a field." }
                }

                // ── memories ──
                Column {
                    id: memCol
                    visible: bz.tab === "memories"
                    width: parent.width; spacing: 8
                    UiInput { id: memIn; width: parent.width; icon: "plus"; placeholder: "Teach a fact — Enter to save"
                              onAccepted: { if (text.trim() !== "") { ai.addMemory(text); text = "" } } }
                    Row {
                        spacing: 6; topPadding: 2; bottomPadding: 4
                        Text { text: bz.br.memories.length + (bz.br.memories.length === 1 ? " memory  ·" : " memories  ·"); color: t.ink3
                               font.family: t.sans; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                        UiIcon { name: "sparkles"; size: 12; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "learned on its own from your chats"; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall
                               anchors.verticalCenter: parent.verticalCenter }
                    }
                    Repeater {
                        model: bz.br.memories
                        Item {
                            id: mr
                            required property var modelData
                            width: memCol.width; height: mt.contentHeight + 18
                            Rectangle { anchors.fill: parent; radius: t.r2; color: mh.hovered ? Qt.alpha(t.ink, .045) : "transparent" }
                            HoverHandler { id: mh }
                            UiIcon { x: 10; y: 10; name: mr.modelData.auto ? "sparkles" : "brain"; size: 13; color: t.ink3 }
                            Text { id: mt; x: 32; y: 9; width: parent.width - 72; text: mr.modelData.text; color: t.ink2; wrapMode: Text.Wrap
                                   font.family: t.sans; font.pixelSize: t.fsBody; textFormat: Text.PlainText }
                            AssistantDeleteButton {
                                anchors { right: parent.right; rightMargin: 4; top: parent.top; topMargin: 4 }
                                box: 26; iconSize: 13; what: "Forget"
                                opacity: mh.hovered || armed ? 1 : 0
                                onConfirmed: ai.deleteMemory(mr.modelData.id)
                            }
                        }
                    }
                    Text { visible: bz.br.memories.length === 0; width: parent.width; topPadding: 12; horizontalAlignment: Text.AlignHCenter
                           wrapMode: Text.Wrap; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall
                           text: "Nothing remembered yet. Teach a fact above, or say “remember that …” in a chat." }
                }

                // ── skills ──
                Column {
                    id: skCol
                    visible: bz.tab === "skills"
                    width: parent.width; spacing: 8
                    Text { width: parent.width; wrapMode: Text.Wrap; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; bottomPadding: 4
                           text: "Routines it performs on command — say the name or a trigger phrase." }
                    Repeater {
                        model: bz.br.skills
                        Rectangle {
                            id: sk
                            required property var modelData
                            width: skCol.width; height: skc.height + 24
                            radius: t.r3; color: skh.hovered ? Qt.alpha(t.ink, .05) : Qt.alpha(t.ink, .025)
                            border.width: 1; border.color: t.line
                            Behavior on color { ColorAnimation { duration: t.fast } }
                            HoverHandler { id: skh }
                            Column {
                                id: skc
                                x: 14; y: 12; width: parent.width - 100; spacing: 4
                                Row {
                                    spacing: 8
                                    Text { text: sk.modelData.name; color: t.ink; font.family: t.sans; font.pixelSize: t.fsHeading; font.weight: Font.Medium }
                                    UiBadge { visible: !!sk.modelData.daily; text: sk.modelData.daily || ""; icon: "clock"; anchors.verticalCenter: parent.verticalCenter }
                                }
                                Text { visible: (sk.modelData.triggers || []).length > 0; width: parent.width; elide: Text.ElideRight
                                       text: "say: " + (sk.modelData.triggers || []).join(", "); color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                                Text { width: parent.width; text: sk.modelData.stepsText || ""; color: t.ink2; wrapMode: Text.Wrap
                                       font.family: t.sans; font.pixelSize: t.fsSmall }
                            }
                            Row {
                                anchors { right: parent.right; rightMargin: 8; top: parent.top; topMargin: 8 }
                                spacing: 2
                                UiIconButton { icon: "play"; tip: "Run now"; box: 28; iconSize: 14; onClicked: ai.runSkill(sk.modelData.id) }
                                AssistantDeleteButton { box: 28; iconSize: 14; what: "Delete skill"; onConfirmed: ai.deleteSkill(sk.modelData.id) }
                            }
                        }
                    }
                    UiButton { visible: !bz.teaching; text: "Teach a skill"; icon: "plus"; size: "sm"
                               onClicked: { bz.teaching = true; bz.skillErr = ""; Qt.callLater(() => skName.focusInput()) } }
                    Rectangle {
                        visible: bz.teaching
                        width: parent.width; height: tf.height + 28; radius: t.r3
                        color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
                        UiBrackets { inset: 5; len: 8; tone: Qt.alpha(t.accent, .6) }
                        Column {
                            id: tf
                            x: 14; y: 14; width: parent.width - 28; spacing: 8
                            Text { text: "New skill"; color: t.ink; font.family: t.sans; font.pixelSize: t.fsHeading; font.weight: Font.Medium }
                            UiInput { id: skName; width: parent.width; h: 34; placeholder: "Name — e.g. Work time" }
                            UiInput { id: skTrig; width: parent.width; h: 34; placeholder: "Also triggered by — e.g. lets work, office mode" }
                            UiInput { id: skHow; width: parent.width; h: 34; placeholder: "What to do — open code, focus mode, play music, volume 30" }
                            UiInput { id: skDaily; width: parent.width; h: 34; icon: "clock"; placeholder: "Every day at (optional) — 09:30" }
                            Row {
                                visible: bz.skillErr !== ""
                                width: parent.width; spacing: 6
                                UiIcon { name: "circle-alert"; size: 13; color: t.danger; y: 1 }
                                Text { width: parent.width - 20; text: bz.skillErr; color: t.danger; wrapMode: Text.Wrap; font.family: t.sans; font.pixelSize: t.fsSmall }
                            }
                            Row {
                                spacing: 6
                                UiButton { text: "Save skill"; variant: "primary"; size: "sm"; onClicked: {
                                    bz.skillErr = ai.addSkill(skName.text, skTrig.text, skHow.text, skDaily.text)
                                    if (bz.skillErr === "") { bz.teaching = false; skName.text = skTrig.text = skHow.text = skDaily.text = ""; win.say("Skill learned") }
                                } }
                                UiButton { text: "Cancel"; variant: "ghost"; size: "sm"; onClicked: bz.teaching = false }
                            }
                        }
                    }
                }

                // ── knowledge ──
                Column {
                    id: knCol
                    visible: bz.tab === "knowledge"
                    width: parent.width; spacing: 8
                    Text { width: parent.width; wrapMode: Text.Wrap; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; bottomPadding: 4
                           text: "Files it reads before answering. PDF, Word, Markdown, text and code — everything stays on this laptop." }
                    Repeater {
                        model: bz.br.knowledge
                        UiRow {
                            id: kr
                            required property var modelData
                            width: knCol.width
                            icon: "file-text"
                            title: modelData.name
                            subtitle: modelData.files + (modelData.files === 1 ? " file · " : " files · ") + modelData.chunks + " passages · " + modelData.path
                            AssistantDeleteButton { box: 26; iconSize: 13; what: "Remove"; onConfirmed: ai.removeKnowledge(kr.modelData.id) }
                        }
                    }
                    Row {
                        spacing: 6; topPadding: 4
                        UiButton { text: "Add file"; icon: "file-plus"; size: "sm"; onClicked: ai.pick("file") }
                        UiButton { text: "Add folder"; icon: "folder-plus"; size: "sm"; onClicked: ai.pick("folder") }
                    }
                    Text { width: parent.width; topPadding: 6; wrapMode: Text.Wrap; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall
                           text: "Small local models can't be retrained here, so this is how it learns." }
                }
            }
        }
    }

    component Label: Row {
        property string text
        property string hint: ""
        spacing: 8
        Text { text: parent.text; color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody; font.weight: Font.Medium }
        Text { text: parent.hint; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; anchors.baseline: parent.children[0].baseline }
    }
    component Area: Rectangle {
        id: ar
        property alias text: ta.text
        property string placeholder: ""
        readonly property bool activeFocus_: ta.activeFocus
        signal leave()
        radius: t.r3
        color: ta.activeFocus ? Qt.lighter(t.raised, 1.06) : ah.hovered ? Qt.lighter(t.raised, 1.04) : t.raised
        border.width: 1; border.color: ta.activeFocus ? Qt.alpha(t.accent, .55) : t.line
        Behavior on border.color { ColorAnimation { duration: t.fast } }
        HoverHandler { id: ah; cursorShape: Qt.IBeamCursor }
        C.ScrollView {
            anchors { fill: parent; margins: 2 }
            C.ScrollBar.vertical: UiScrollBar {}
            C.TextArea {
                id: ta
                background: null; wrapMode: C.TextArea.Wrap; padding: 10
                color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody
                placeholderText: ar.placeholder; placeholderTextColor: t.ink3
                selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                onActiveFocusChanged: if (!activeFocus) ar.leave()
            }
        }
    }
}
