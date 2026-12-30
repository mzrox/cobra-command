// AI tab: chats rail · conversation with an agent that acts on the computer · PIN-locked brain drawer.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

Item {
    id: av
    property bool active: false
    property string sid: ""
    property var sessList: []
    property var msgs: []
    property var br: ({instructions: "", name: "COBRA", about: "", memories: [], skills: [], knowledge: [], model: "", autonomy: "ask"})
    property var modelList: []
    property string streamText: ""
    property bool busy: false
    property string status: ""
    property bool teaching: false
    property string skillErr: ""
    property bool unlocked: false                                  // brain drawer is PIN-protected and hidden by default
    property bool askingPin: false
    property bool railOpen: true
    property var attach: []                                        // files waiting to be sent: {path, name, image, size}
    property var expanded: ({})                                    // tool rows opened by you (keyed by message time)
    readonly property color violet: "#a78bfa"
    readonly property string herName: br.name || "COBRA"

    function toggleBrain() { if (unlocked) unlocked = false; else { askingPin = true; pinBox.start() } }
    property string _sessRaw: ""
    property string _brRaw: ""
    function reloadSessions() {
        const j = ai.sessions()
        if (j !== _sessRaw) { _sessRaw = j; sessList = JSON.parse(j) }    // unchanged: the chat list keeps its scroll + hover
        if (sid === "" || !sessList.some(s => s.id === sid)) sid = sessList.length ? sessList[0].id : ""
    }
    function reloadMsgs() {
        const keep = chat.follow ? -1 : chat.contentY              // reading older messages? stay where you are
        chat.programmatic = true
        msgs = sid ? JSON.parse(ai.messages(sid)) : []
        chat.programmatic = false
        if (keep < 0) chat.toEnd()
        else Qt.callLater(() => { chat.programmatic = true; chat.contentY = keep; chat.programmatic = false })
    }
    function reloadBrain() { const j = ai.brain(); if (j !== _brRaw) { _brRaw = j; br = JSON.parse(j) } ai.modelsAsync() }
    function open(s) { sid = s; streamText = ""; chat.follow = true; reloadMsgs(); input.forceActiveFocus() }
    function newChat() { open(ai.newSession()) }
    function focusInput() { input.forceActiveFocus() }
    function addFile(pathOrUrl) {
        const j = ai.fileInfo(pathOrUrl)
        if (j === "") return
        const f = JSON.parse(j)
        if (!attach.some(a => a.path === f.path)) attach = attach.concat([f])
    }
    function send() {
        const t = input.text.trim()
        if (t === "" && attach.length === 0) return
        if (sid === "") sid = ai.newSession()
        chat.follow = true
        ai.sendWith(sid, t, JSON.stringify(attach.map(a => a.path)))
        input.text = ""; attach = []
    }
    function copy(t) { sys.copy(t); win.say("⧉  copied") }
    function lastAssistant() { for (let i = msgs.length - 1; i >= 0; i--) if (msgs[i].role === "assistant") return i; return -1 }
    function prettyModel(n) { return n === "claude" ? "Claude" : n.replace(":latest", "").replace("huihui_ai/", "").replace("-abliterated", " uncensored") }

    onActiveChanged: if (!active) { unlocked = false; askingPin = false; modelMenu.close() }
                     else { reloadSessions(); reloadMsgs(); reloadBrain(); ai.warm(); input.forceActiveFocus() }
    onSidChanged: reloadMsgs()
    Component.onCompleted: { reloadSessions(); reloadBrain() }

    Connections {
        target: ai
        function onChanged() { av.reloadSessions(); av.reloadBrain() }
        function onMessagesChanged(s) { if (s === av.sid) { av.streamText = ""; av.reloadMsgs() } }
        function onStream(s, t) { if (s === av.sid) { av.streamText = t; chat.toEnd() } }
        function onBusyChanged(b) { av.busy = b; if (b) chat.toEnd() }
        function onStatusChanged(t) { av.status = t }
        function onToast(t) { win.say(t) }
        function onModelsReady(json) { av.modelList = JSON.parse(json) }
        function onFilesPicked(json) { JSON.parse(json).forEach(p => av.addFile(p)); input.forceActiveFocus() }
    }

    // ════ CHATS RAIL ════
    Rectangle {
        id: rail
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: av.railOpen ? 248 : 0
        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        clip: true
        radius: 14; color: c.panel; border.width: av.railOpen ? 1 : 0; border.color: c.line
        Item {
            width: 248; height: parent.height
            Row {
                id: railHead
                x: 18; y: 15; spacing: 9                          // same header as every Panel: label · count chip
                Text { id: railLbl; text: "CHATS"; color: c.soft; font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 2.5 }
                Rectangle {
                    anchors.verticalCenter: railLbl.verticalCenter
                    width: railCnt.width + 12; height: 17; radius: 8.5
                    color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.12)
                    Text { id: railCnt; anchors.centerIn: parent; text: av.sessList.length; color: c.cyan; font.family: c.mono; font.pixelSize: 11; font.bold: true }
                }
            }
            IconBtn { anchors { right: parent.right; rightMargin: 10; verticalCenter: railHead.verticalCenter } glyph: "+"; tip: "New chat"; onClicked: av.newChat() }
            TextField {
                id: chatFilter
                anchors { left: parent.left; right: parent.right; top: railHead.bottom; margins: 12; topMargin: 14 }
                height: 32; leftPadding: 30
                placeholderText: "Search chats"; placeholderTextColor: c.faint; color: c.ice; font.family: c.sans; font.pixelSize: 12
                background: Rectangle { radius: 10; color: c.base; border.width: 1; border.color: chatFilter.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : c.line
                                        Text { x: 10; anchors.verticalCenter: parent.verticalCenter; text: "⌕"; color: c.faint; font.pixelSize: 14 } }
            }
            ListView {
                id: sessView
                anchors { left: parent.left; right: parent.right; top: chatFilter.bottom; bottom: railFoot.top; margins: 8; topMargin: 10 }
                clip: true; spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                model: av.sessList.filter(s => chatFilter.text === "" || s.title.toLowerCase().indexOf(chatFilter.text.toLowerCase()) >= 0)
                ScrollBar.vertical: ThinBar {}
                delegate: Rectangle {
                    id: srow
                    required property var modelData
                    readonly property bool cur: modelData.id === av.sid
                    width: ListView.view.width - 4; height: 50; radius: 11
                    color: cur ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.09) : sMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.04) : "transparent"
                    Behavior on color { ColorAnimation { duration: 70 } }
                    scale: sMa.pressed ? 0.985 : 1
                    Behavior on scale { NumberAnimation { duration: 90 } }
                    Rectangle { visible: srow.cur; anchors { left: parent.left; leftMargin: 3; verticalCenter: parent.verticalCenter }
                                width: 3; height: 20; radius: 1.5; color: c.cyan }
                    HoverHandler { id: sMa_hh }
                    MouseArea { id: sMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: av.open(srow.modelData.id) }
                    Column {
                        anchors { left: parent.left; leftMargin: 14; right: sdel.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Text { width: parent.width; text: srow.modelData.title; color: srow.cur ? c.ice : c.soft; elide: Text.ElideRight
                               font.family: c.sans; font.pixelSize: 13; font.weight: srow.cur ? Font.Medium : Font.Normal; textFormat: Text.PlainText }
                        Text { text: srow.modelData.ago + "  ·  " + srow.modelData.count + " messages"; color: c.faint; font.family: c.sans; font.pixelSize: 10 }
                    }
                    Btn {
                        id: sdel
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        opacity: sMa_hh.hovered || armed || hovered ? 1 : 0
                        enabled: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        glyph: "✕"; fontSize: 9; danger: true; confirm: true; implicitHeight: 24; implicitWidth: armed ? 52 : 24
                        onClicked: ai.deleteSession(srow.modelData.id)
                    }
                }
                Empty { visible: av.sessList.length === 0; text: "no chats yet" }
            }
            Rectangle {
                id: railFoot
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 10 }
                height: 40; radius: 11
                color: bMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
                Behavior on color { ColorAnimation { duration: 70 } }
                Row {
                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 10
                    Text { text: av.unlocked ? "◈" : "⚿"; color: av.unlocked ? c.cyan : c.muted; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "Brain"; color: c.soft; font.family: c.sans; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                }
                Text { anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                       text: "Ctrl+B"; color: c.faint; font.family: c.mono; font.pixelSize: 10 }
                HoverHandler { id: bMa_hh }
                MouseArea { id: bMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: av.toggleBrain() }
            }
        }
    }

    // ════ CONVERSATION ════
    Rectangle {
        id: stage
        anchors { left: rail.right; leftMargin: av.railOpen ? 14 : 0; right: parent.right; top: parent.top; bottom: parent.bottom }
        Behavior on anchors.leftMargin { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        radius: 14; color: c.panel; border.width: 1; border.color: c.line
        clip: true

        // header
        Item {
            id: head
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 62
            IconBtn { id: railBtn; x: 12; anchors.verticalCenter: parent.verticalCenter; glyph: "☰"; tip: av.railOpen ? "Hide chats" : "Show chats"
                      onClicked: av.railOpen = !av.railOpen }
            Orb { id: headOrb; anchors { left: railBtn.right; leftMargin: 10; verticalCenter: parent.verticalCenter } size: 34; live: av.busy }
            Column {
                anchors { left: headOrb.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 2
                Text { text: av.herName; color: c.ice; font.family: c.sans; font.pixelSize: 15; font.weight: Font.DemiBold }
                Row {
                    spacing: 6
                    Rectangle { width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter
                                color: av.status === "waiting for you" ? c.amber : av.busy ? c.cyan : c.green
                                SequentialAnimation on opacity { running: av.busy && av.active && !cfg.reduceMotion; loops: Animation.Infinite
                                    NumberAnimation { to: 0.25; duration: 500 } NumberAnimation { to: 1; duration: 500 } } }
                    Text { text: av.busy ? (av.status || "thinking") + "…" : "online · private · on this laptop"
                           color: av.busy ? c.cyan : c.muted; font.family: av.busy && av.status.startsWith("$") ? c.mono : c.sans; font.pixelSize: 11
                           width: Math.min(implicitWidth, head.width - 520); elide: Text.ElideRight }
                }
            }
            Row {
                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                spacing: 8
                Pill {                                                         // autonomy
                    text: av.br.autonomy === "full" ? "⚡  Full auto" : "◆  Asks before risky"
                    hot: av.br.autonomy === "full"; hotColor: c.amber
                    tip: av.br.autonomy === "full" ? "She runs everything without asking. Click to make her ask before risky actions."
                                                   : "She asks before rm, sudo, kill, shutdown… Click for full auto."
                    onClicked: ai.setAutonomy(av.br.autonomy === "full" ? "ask" : "full")
                }
                Pill {                                                         // model
                    id: modelPill
                    text: "◎  " + av.prettyModel(av.br.local ? (av.br.model.split(" · ")[1] || "") : "claude")
                    tip: "Model"
                    onClicked: modelMenu.open()
                    Popup {
                        id: modelMenu
                        y: modelPill.height + 6; x: modelPill.width - width
                        width: 280; padding: 6
                        background: Rectangle { radius: 12; color: c.raised; border.width: 1; border.color: c.line }
                        contentItem: Column {
                            spacing: 2
                            Repeater {
                                model: av.modelList.concat([{name: "claude", size: "uses tokens"}])
                                Rectangle {
                                    required property var modelData
                                    readonly property bool on: modelData.name === "claude" ? !av.br.local : (av.br.local && av.br.model.indexOf(modelData.name) >= 0)
                                    width: 268; height: 38; radius: 9
                                    color: mMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                                    Text { x: 12; anchors.verticalCenter: parent.verticalCenter; text: av.prettyModel(parent.modelData.name)
                                           color: parent.on ? c.cyan : c.soft; font.family: c.sans; font.pixelSize: 13 }
                                    Text { anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                                           text: parent.on ? "✓" : parent.modelData.size; color: parent.on ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 10 }
                                    HoverHandler { id: mMa_hh }
                                    MouseArea { id: mMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: { ai.setModel(parent.modelData.name); modelMenu.close() } }
                                }
                            }
                        }
                    }
                }
                IconBtn { glyph: "+"; tip: "New chat"; onClicked: av.newChat() }
            }
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: c.line; opacity: 0.7 }
        }

        // messages
        ListView {
            id: chat
            anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: composer.top; bottomMargin: 8 }
            clip: true; spacing: 18
            topMargin: 18; bottomMargin: 10
            model: av.msgs
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600; maximumFlickVelocity: 4200
            cacheBuffer: 1200
            ScrollBar.vertical: ThinBar {}
            readonly property real colW: Math.min(width - 48, 800)
            readonly property real colX: (width - colW) / 2
            // stick to the bottom only while you're at the bottom; scroll up and it leaves you alone
            property bool follow: true
            property bool programmatic: false
            function toEnd(force) {
                if (force) follow = true
                if (!follow) return
                Qt.callLater(() => { programmatic = true; positionViewAtEnd(); programmatic = false })
            }
            readonly property bool nearEnd: contentY + height >= originY + contentHeight - 40
            onContentYChanged: if (!programmatic && (moving || dragging || flicking || (ScrollBar.vertical && ScrollBar.vertical.pressed))) follow = nearEnd
            onMovementEnded: follow = nearEnd

            delegate: Item {
                id: m
                required property var modelData
                required property int index
                readonly property bool mine: modelData.role === "user"
                readonly property bool tool: modelData.role === "tool"
                readonly property bool note: modelData.kind === "note"
                readonly property bool fresh: (modelData.t || 0) > Date.now() / 1000 - 3
                width: chat.width
                height: body.height
                HoverHandler { id: mHov }

                opacity: fresh ? 0 : 1
                Component.onCompleted: if (fresh) appear.start()
                ParallelAnimation {
                    id: appear
                    NumberAnimation { target: m; property: "opacity"; to: 1; duration: 260; easing.type: Easing.OutCubic }
                    NumberAnimation { target: body; property: "y"; from: 10; to: 0; duration: 300; easing.type: Easing.OutCubic }
                }

                Item {
                    id: body
                    x: chat.colX; width: chat.colW
                    height: m.mine ? userCol.height : m.tool ? toolRow.height : herCol.height

                    // ── you ──
                    Column {
                        id: userCol
                        visible: m.mine
                        anchors.right: parent.right
                        width: parent.width
                        spacing: 6
                        Flow {
                            visible: !!m.modelData.files
                            anchors.right: parent.right
                            width: Math.min(parent.width * 0.8, 560); layoutDirection: Qt.RightToLeft; spacing: 6
                            Repeater {
                                model: m.modelData.files || []
                                FileTile { required property var modelData; file: modelData }
                            }
                        }
                        Rectangle {
                            visible: m.modelData.content !== ""
                            anchors.right: parent.right
                            width: Math.min(meas.implicitWidth + 32, parent.width * 0.78); height: ut.contentHeight + 22
                            radius: 18; bottomRightRadius: 6
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.16) }
                                GradientStop { position: 1; color: Qt.rgba(0.655, 0.545, 0.98, 0.16) } }
                            border.width: 1; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.28)
                            Text { id: meas; visible: false; text: m.modelData.content; font: ut.font; textFormat: Text.PlainText }
                            TextEdit {
                                id: ut
                                x: 16; y: 11; width: parent.width - 32
                                text: m.modelData.content; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                                textFormat: TextEdit.PlainText; color: c.ice; font.family: c.sans; font.pixelSize: 14
                                selectionColor: c.cyan; selectedTextColor: "#03141a"
                            }
                        }
                        Row {
                            anchors.right: parent.right; spacing: 2
                            opacity: mHov.hovered ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 120 } }
                            IconBtn { glyph: "⧉"; small: true; tip: "Copy"; onClicked: av.copy(m.modelData.content) }
                            IconBtn { glyph: "✎"; small: true; tip: "Edit & resend"; onClicked: { input.text = m.modelData.content; input.forceActiveFocus(); input.cursorPosition = input.length } }
                        }
                    }

                    // ── her ──
                    Item {
                        id: herCol
                        visible: !m.mine && !m.tool
                        width: parent.width; height: Math.max(hc.height, 30)
                        Orb { visible: !m.note; size: 26; y: 2 }
                        Column {
                            id: hc
                            x: 40; width: parent.width - 40
                            spacing: 8
                            TextEdit {
                                id: ht
                                width: parent.width
                                text: m.modelData.content; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                                textFormat: TextEdit.MarkdownText
                                color: m.note ? c.muted : (m.modelData.content || "").startsWith("!") ? c.red : c.soft
                                font.family: c.sans; font.pixelSize: m.note ? 13 : 14; font.italic: m.note
                                selectionColor: c.cyan; selectedTextColor: "#03141a"
                                onLinkActivated: (l) => Qt.openUrlExternally(l)
                                HoverHandler { enabled: ht.hoveredLink !== ""; cursorShape: Qt.PointingHandCursor }
                            }
                            Column {                                       // desktop actions
                                visible: !!m.modelData.steps
                                width: parent.width; spacing: 5
                                Repeater {
                                    model: m.modelData.stepsText || []
                                    Row {
                                        required property var modelData
                                        required property int index
                                        spacing: 10
                                        Text { text: m.modelData.status ? "✓" : (index + 1) + "."; color: m.modelData.status ? c.green : c.cyan; font.family: c.mono; font.pixelSize: 12 }
                                        Text { text: modelData; color: c.soft; font.family: c.sans; font.pixelSize: 13; width: hc.width - 30; wrapMode: Text.Wrap }
                                    }
                                }
                                Btn { visible: !m.modelData.status; text: "Do it"; glyph: "▶"; active: true; onClicked: ai.runCard(av.sid, m.index) }
                            }
                            Column {                                       // commands from an answer
                                visible: !!m.modelData.cmds
                                width: parent.width; spacing: 6
                                Repeater {
                                    model: m.modelData.cmds || []
                                    Rectangle {
                                        required property var modelData
                                        width: hc.width; height: Math.max(38, ct.height + 16); radius: 10
                                        color: c.base; border.width: 1; border.color: c.line
                                        TextEdit { id: ct; anchors { left: parent.left; leftMargin: 12; right: rb.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                                   text: "$ " + modelData; readOnly: true; selectByMouse: true; color: c.ice; font.family: c.mono; font.pixelSize: 12
                                                   wrapMode: TextEdit.WrapAnywhere; selectionColor: c.cyan; selectedTextColor: "#03141a" }
                                        Btn { id: rb; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                              text: "Run"; glyph: "▶"; fontSize: 11; implicitHeight: 26; confirm: /\b(rm|sudo|dd|mkfs|kill|reboot|shutdown)\b/.test(modelData)
                                              onClicked: ai.runCmd(av.sid, modelData) }
                                    }
                                }
                            }
                            Row {                                          // hover actions
                                visible: !m.note
                                spacing: 2; height: 24
                                opacity: mHov.hovered ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 120 } }
                                IconBtn { glyph: "⧉"; small: true; tip: "Copy"; onClicked: av.copy(m.modelData.content) }
                                IconBtn { readonly property bool talking: voice.speakingKey === String(m.modelData.t)       // read aloud (local voice)
                                          glyph: ""; small: true; tip: talking ? "Stop speaking" : "Speak"
                                          onClicked: voice.speak(m.modelData.content, String(m.modelData.t))
                                          HoverHandler { id: spkHov }
                                          Text { anchors.centerIn: parent; text: String.fromCodePoint(parent.talking ? 0xF04DB : 0xF057E); font.family: c.mono; font.pixelSize: 14
                                                 color: parent.talking ? c.cyan : spkHov.hovered ? c.ice : c.muted } }
                                IconBtn { visible: m.index === av.lastAssistant() && !av.busy; glyph: "↻"; small: true; tip: "Try again"; onClicked: ai.retry(av.sid) }
                                IconBtn { glyph: "✕"; small: true; tip: "Delete"; onClicked: ai.deleteMessage(av.sid, m.index) }
                                Text { text: "   " + (m.modelData.model || ""); color: c.faint; font.family: c.mono; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
                            }
                        }
                    }

                    // ── a step she took ──
                    Rectangle {
                        id: toolRow
                        visible: m.tool
                        readonly property string st: m.modelData.status || (m.modelData.code === 0 ? "ok" : m.modelData.code !== undefined ? "err" : "ok")
                        readonly property bool open: !!av.expanded[m.modelData.t] || st === "ask"
                        x: 40; width: parent.width - 40
                        height: tcol.height + 16
                        radius: 11
                        color: st === "ask" ? Qt.rgba(1, 0.71, 0.28, 0.08) : tMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.04) : Qt.rgba(1, 1, 1, 0.02)
                        border.width: 1; border.color: st === "ask" ? Qt.rgba(1, 0.71, 0.28, 0.55) : st === "err" ? Qt.rgba(1, 0.3, 0.43, 0.35) : c.line
                        Behavior on color { ColorAnimation { duration: 70 } }
                        HoverHandler { id: tMa_hh }
                        MouseArea { id: tMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { const e = Object.assign({}, av.expanded); e[m.modelData.t] = !e[m.modelData.t]; av.expanded = e } }
                        Column {
                            id: tcol
                            x: 12; y: 8; width: parent.width - 24
                            spacing: 8
                            Row {
                                width: parent.width; spacing: 10
                                Item {
                                    width: 16; height: 16; anchors.verticalCenter: parent.verticalCenter
                                    Text { anchors.centerIn: parent; font.pixelSize: 12; font.family: c.mono
                                           text: ({ok: "✓", err: "✕", ask: "!", denied: "⊘", running: "◠"})[toolRow.st] || "·"
                                           color: ({ok: c.green, err: c.red, ask: c.amber, denied: c.faint, running: c.cyan})[toolRow.st] || c.muted
                                           RotationAnimator on rotation { running: toolRow.st === "running" && av.active; from: 0; to: 360; duration: 800; loops: Animation.Infinite } }
                                }
                                Text { width: parent.width - 60; anchors.verticalCenter: parent.verticalCenter
                                       text: m.modelData.cmd || m.modelData.tool || ""; color: toolRow.st === "denied" ? c.faint : c.soft
                                       font.family: c.mono; font.pixelSize: 12; elide: Text.ElideRight; textFormat: Text.PlainText }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: toolRow.open ? "⌄" : "›"; color: c.faint; font.pixelSize: 11
                                       visible: toolRow.st !== "ask" && toolRow.st !== "running" }
                            }
                            Column {                                         // permission request
                                visible: toolRow.st === "ask"
                                width: parent.width; spacing: 8
                                Text { text: av.herName + " wants to do this. Allow it?"; color: c.amber; font.family: c.sans; font.pixelSize: 12 }
                                Row {
                                    spacing: 6
                                    Btn { text: "Allow"; glyph: "✓"; active: true; onClicked: ai.approve(av.sid, m.modelData.aid, "allow") }
                                    Btn { text: "Allow all in this chat"; onClicked: ai.approve(av.sid, m.modelData.aid, "always") }
                                    Btn { text: "Deny"; danger: true; onClicked: ai.approve(av.sid, m.modelData.aid, "deny") }
                                }
                            }
                            Rectangle {                                      // output
                                visible: toolRow.open && toolRow.st !== "ask" && (m.modelData.content || "") !== ""
                                width: parent.width; height: Math.min(outT.contentHeight + 16, 280); radius: 8
                                color: c.base; clip: true
                                Flickable {
                                    anchors { fill: parent; margins: 8 }
                                    contentHeight: outT.contentHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
                                    ScrollBar.vertical: ThinBar {}
                                    TextEdit { id: outT; width: parent.width - 10; text: m.modelData.content || ""; readOnly: true; selectByMouse: true
                                               wrapMode: TextEdit.WrapAnywhere; color: c.soft; font.family: c.mono; font.pixelSize: 11
                                               selectionColor: c.cyan; selectedTextColor: "#03141a" }
                                }
                                IconBtn { anchors { right: parent.right; top: parent.top; margins: 4 } glyph: "⧉"; small: true; tip: "Copy output"
                                          onClicked: av.copy(m.modelData.content) }
                            }
                        }
                    }
                }
            }

            footer: Item {                                                 // her live reply
                width: chat.width
                height: av.busy || av.streamText !== "" ? live.height + 18 : 0
                Item {
                    id: live
                    visible: parent.height > 0
                    x: chat.colX; y: 18; width: chat.colW; height: Math.max(liveCol.height, 30)
                    Orb { size: 26; y: 2; live: true }
                    Column {
                        id: liveCol
                        x: 40; width: parent.width - 40; spacing: 6
                        TextEdit {
                            visible: av.streamText !== ""
                            width: parent.width
                            text: av.streamText; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; textFormat: TextEdit.MarkdownText
                            color: c.soft; font.family: c.sans; font.pixelSize: 14
                            selectionColor: c.cyan; selectedTextColor: "#03141a"
                        }
                        Row {
                            visible: av.streamText === ""
                            spacing: 5; height: 22
                            Repeater {
                                model: 3
                                Rectangle {
                                    required property int index
                                    width: 7; height: 7; radius: 3.5; color: c.cyan; anchors.verticalCenter: parent.verticalCenter
                                    SequentialAnimation on opacity {
                                        loops: Animation.Infinite; running: av.busy && av.active && !cfg.reduceMotion
                                        PauseAnimation { duration: index * 160 }
                                        NumberAnimation { to: 0.2; duration: 380 } NumberAnimation { to: 1; duration: 380 }
                                    }
                                }
                            }
                            Text { leftPadding: 8; text: av.status; color: c.muted; font.family: av.status.startsWith("$") ? c.mono : c.sans; font.pixelSize: 12
                                   anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, liveCol.width - 60); elide: Text.ElideRight }
                        }
                        IconBtn { visible: av.streamText !== ""; glyph: "⧉"; small: true; tip: "Copy so far"; onClicked: av.copy(av.streamText) }
                    }
                }
            }
        }

        // empty state
        Column {
            anchors { horizontalCenter: chat.horizontalCenter; verticalCenter: chat.verticalCenter; verticalCenterOffset: -20 }
            visible: av.msgs.length === 0 && !av.busy
            spacing: 18
            width: Math.min(chat.width - 60, 620)
            Orb { anchors.horizontalCenter: parent.horizontalCenter; size: 64; live: false }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "What should I do?"
                   color: c.ice; font.family: c.sans; font.pixelSize: 24; font.weight: Font.DemiBold }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeight: 1.35
                   text: av.herName + " runs on this laptop and can actually do things: run commands, edit files, search the web, control your desktop, even edit her own code. Attach images or documents with ⊕ or by dropping them here."
                   color: c.muted; font.family: c.sans; font.pixelSize: 13 }
            Flow {
                width: parent.width; spacing: 8
                Repeater {
                    model: ["what's eating my disk space?", "find the 10 biggest files in my home folder", "tidy my Downloads into folders by type",
                            "search the web for the newest KDE Plasma release", "volume 30 and play music", "give yourself a new greeting message"]
                    Pill { required property string modelData; text: modelData; onClicked: { input.text = modelData; input.forceActiveFocus() } }
                }
            }
        }

        // ↓ back to the latest message
        Rectangle {
            visible: !chat.follow && av.msgs.length > 0
            anchors { horizontalCenter: chat.horizontalCenter; bottom: composer.top; bottomMargin: 14 }
            width: jl.width + 26; height: 30; radius: 15
            color: jMa_hh.hovered ? c.base : c.raised; border.width: 1; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5)
            Text { id: jl; anchors.centerIn: parent; text: av.busy ? "↓  new reply" : "↓  latest"; color: c.cyan; font.family: c.sans; font.pixelSize: 12 }
            HoverHandler { id: jMa_hh }
            MouseArea { id: jMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chat.toEnd(true) }
        }

        // composer
        Rectangle {
            id: composer
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 14 }
            width: Math.min(parent.width - 28, 840)
            height: compCol.height + 20
            radius: 20; color: c.raised
            border.width: 1; border.color: input.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.55) : c.line
            Behavior on border.color { ColorAnimation { duration: 150 } }
            Column {
                id: compCol
                x: 12; y: 10; width: parent.width - 24
                spacing: 8
                Flow {                                                       // attachments waiting to send
                    visible: av.attach.length > 0
                    width: parent.width; spacing: 6
                    Repeater {
                        model: av.attach
                        FileTile { required property var modelData; required property int index; file: modelData; removable: true
                                   onRemove: av.attach = av.attach.filter((_, i) => i !== index) }
                    }
                }
                Item {
                    width: parent.width; height: Math.min(Math.max(input.implicitHeight, 36), 180)
                    IconBtn { id: attachBtn; anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 2 } glyph: "⊕"; tip: "Attach images or documents (or paste / drop them)"
                              onClicked: ai.pickFiles() }
                    IconBtn {                                                   // dictate (local Whisper) → inserted here
                        id: micBtn
                        readonly property bool rec: voice.state === "listening"
                        property bool here: av.active
                        onHereChanged: voice.setComposer(here)
                        anchors { left: attachBtn.right; bottom: parent.bottom; bottomMargin: 2 }
                        glyph: ""
                        tip: rec ? "Stop & insert" : "Dictate (" + voice.hotkey + ")"
                        onClicked: voice.toggle("composer")
                        Rectangle { anchors.fill: parent; radius: width / 2; color: Qt.rgba(1, 0.3, 0.43, 0.14); border.width: 1; border.color: c.red; visible: micBtn.rec }
                        HoverHandler { id: micHov }
                        Text { anchors.centerIn: parent; font.family: c.mono; font.pixelSize: 18
                               text: String.fromCodePoint(micBtn.rec ? 0xF04DB : voice.state === "transcribing" ? 0xF01D8 : 0xF036C)
                               color: micBtn.rec ? c.red : voice.state === "transcribing" ? c.cyan : micHov.hovered ? c.ice : c.muted }
                        Connections {
                            target: voice
                            function onDictated(t, where) {
                                if (where !== "composer") return
                                const p = input.cursorPosition, before = input.text.slice(0, p)
                                input.insert(p, (before !== "" && !/\s$/.test(before) ? " " : "") + t)
                                input.forceActiveFocus()
                            }
                        }
                    }
                    ScrollView {
                        anchors { left: micBtn.right; leftMargin: 6; right: sendBtn.left; rightMargin: 8; top: parent.top; bottom: parent.bottom }
                        ScrollBar.vertical: ThinBar {}
                        TextArea {
                            id: input
                            background: null; wrapMode: TextArea.Wrap; topPadding: 8; bottomPadding: 8
                            color: c.ice; font.family: c.sans; font.pixelSize: 14
                            placeholderText: "Tell " + av.herName + " what to do…"
                            placeholderTextColor: c.faint
                            selectionColor: c.cyan; selectedTextColor: "#03141a"
                            Keys.onPressed: (e) => {
                                if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) { av.send(); e.accepted = true }
                                else if (e.key === Qt.Key_V && (e.modifiers & Qt.ControlModifier)) {
                                    const p = ai.pasteImage()
                                    if (p !== "") { av.addFile(p); e.accepted = true }
                                }
                            }
                        }
                    }
                    Rectangle {
                        id: sendBtn
                        anchors { right: parent.right; bottom: parent.bottom }
                        width: 38; height: 38; radius: 19
                        readonly property bool ready: av.busy || input.text.trim() !== "" || av.attach.length > 0
                        opacity: ready ? 1 : 0.35
                        scale: sMa2.pressed ? 0.92 : sMa2_hh.hovered ? 1.06 : 1
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: av.busy ? "#ff6b81" : c.cyan }
                            GradientStop { position: 1; color: av.busy ? "#ff8a5c" : av.violet } }
                        Text { anchors.centerIn: parent; text: av.busy ? "■" : "↑"; color: "#061018"; font.pixelSize: av.busy ? 13 : 18; font.bold: true }
                        HoverHandler { id: sMa2_hh }
                        MouseArea { id: sMa2; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: av.busy ? ai.stop() : av.send() }
                    }
                }
            }
        }

        VoiceOverlay { anchors { horizontalCenter: composer.horizontalCenter; bottom: composer.top; bottomMargin: 14 } }

        // drop files anywhere on the conversation
        DropArea {
            id: drop
            anchors.fill: parent
            onDropped: (d) => { if (d.hasUrls) { d.urls.forEach(u => av.addFile(u.toString())); d.accept(Qt.CopyAction) } }
        }
        Rectangle {
            anchors { fill: parent; margins: 10 }
            visible: drop.containsDrag
            radius: 14; color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.08)
            border.width: 2; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6)
            Text { anchors.centerIn: parent; text: "Drop to attach"; color: c.cyan; font.family: c.sans; font.pixelSize: 18; font.weight: Font.DemiBold }
        }
    }

    // ════ BRAIN DRAWER (PIN-locked) ════
    MouseArea {
        anchors.fill: parent
        visible: av.unlocked
        onClicked: { av.unlocked = false; av.focusInput() }
        Rectangle { anchors.fill: parent; color: "#000"; opacity: 0.35; radius: 14 }
    }
    Rectangle {
        id: drawer
        anchors { top: parent.top; bottom: parent.bottom }
        width: 420
        x: av.unlocked ? parent.width - width : parent.width + 20
        visible: x < parent.width
        Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        radius: 14; color: c.panel; border.width: 1; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.3)
        MouseArea { anchors.fill: parent }
        Row {
            id: dHead
            x: 18; y: 18; spacing: 9
            Text { text: "◈"; color: c.cyan; font.pixelSize: 13 }
            Text { text: "BRAIN"; color: c.soft; font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 2.5 }
        }
        Btn { anchors { right: parent.right; rightMargin: 12; verticalCenter: dHead.verticalCenter } text: "Lock"; glyph: "⚿"; fontSize: 11; implicitHeight: 26
              onClicked: { av.unlocked = false; av.focusInput() } }
        Flickable {
            anchors { left: parent.left; right: parent.right; top: dHead.bottom; bottom: parent.bottom; margins: 16; topMargin: 16 }
            clip: true
            contentHeight: bcol.height + 10
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ThinBar {}
            Column {
                id: bcol
                width: parent.width - 10
                spacing: 10
                    // identity
                    SecHead { title: "IDENTITY"; hint: "who it is · who you are" }
                    Field {
                        id: nameIn; width: parent.width; text: av.br.name || "COBRA"
                        placeholderText: "its name — e.g. COBRA, Jarvis, Max"
                        onEditingFinished: ai.setIdentity(text, aboutIn.text)
                    }
                    Text { text: "PERSONALITY · how it talks to you"; color: c.faint; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 1 }
                    Rectangle {
                        width: parent.width; height: 120; radius: 10; color: c.base; border.width: 1
                        border.color: instr.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : c.line
                        ScrollView {
                            anchors { fill: parent; margins: 4 }
                            ScrollBar.vertical: ThinBar {}
                            TextArea {
                                id: instr
                                text: av.br.instructions; wrapMode: TextArea.Wrap; background: null
                                color: c.soft; font.family: c.sans; font.pixelSize: 12
                                selectionColor: c.cyan; selectedTextColor: "#03141a"
                                onActiveFocusChanged: if (!activeFocus) ai.setInstructions(text)
                            }
                        }
                    }
                    Text { text: "ABOUT ME · anything you want it to always know"; color: c.faint; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 1 }
                    Rectangle {
                        width: parent.width; height: 92; radius: 10; color: c.base; border.width: 1
                        border.color: aboutIn.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : c.line
                        ScrollView {
                            anchors { fill: parent; margins: 4 }
                            ScrollBar.vertical: ThinBar {}
                            TextArea {
                                id: aboutIn
                                text: av.br.about; wrapMode: TextArea.Wrap; background: null
                                placeholderText: "who you are, what you do, your goals, people in your life…"; placeholderTextColor: c.faint
                                color: c.soft; font.family: c.sans; font.pixelSize: 12
                                selectionColor: c.cyan; selectedTextColor: "#03141a"
                                onActiveFocusChanged: if (!activeFocus) ai.setIdentity(nameIn.text, text)
                            }
                        }
                    }

                    // memories
                    SecHead { title: "MEMORIES"; n: av.br.memories.length; hint: "✦ = learned on its own" }
                    TextField {
                        id: memIn
                        width: parent.width; height: 34
                        placeholderText: "+ teach a fact, Enter to save"; placeholderTextColor: c.faint
                        color: c.ice; font.family: c.sans; font.pixelSize: 12
                        background: Rectangle { radius: 9; color: c.base; border.width: 1; border.color: memIn.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : c.line }
                        onAccepted: { if (text.trim() !== "") { ai.addMemory(text); text = "" } }
                    }
                    Repeater {
                        model: av.br.memories
                        Row2 { required property var modelData; text: (modelData.auto ? "✦ " : "") + modelData.text; onRemove: ai.deleteMemory(modelData.id) }
                    }

                    // skills
                    SecHead { title: "SKILLS"; n: av.br.skills.length; hint: "routines it performs on command" }
                    Repeater {
                        model: av.br.skills
                        Rectangle {
                            required property var modelData
                            width: bcol.width; height: skc.height + 16; radius: 10
                            color: skMa_hh.hovered ? c.raised : Qt.rgba(1, 1, 1, 0.02); border.width: 1; border.color: c.line
                            HoverHandler { id: skMa_hh }
                            MouseArea { id: skMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                            Column {
                                id: skc
                                x: 12; y: 8; width: parent.width - 90; spacing: 3
                                Text { text: modelData.name + (modelData.daily ? "   ⏰ " + modelData.daily : ""); color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium }
                                Text { width: parent.width; visible: modelData.triggers.length > 0; text: "say: " + modelData.triggers.join(", ")
                                       color: c.cyan; font.family: c.mono; font.pixelSize: 10; elide: Text.ElideRight }
                                Text { width: parent.width; text: modelData.stepsText; color: c.muted; font.family: c.sans; font.pixelSize: 11; wrapMode: Text.Wrap }
                            }
                            Row {
                                anchors { right: parent.right; rightMargin: 8; top: parent.top; topMargin: 8 }
                                spacing: 4
                                Btn { glyph: "▶"; fontSize: 10; implicitHeight: 26; implicitWidth: 30; onClicked: ai.runSkill(modelData.id) }
                                Btn { glyph: "✕"; fontSize: 9; implicitHeight: 26; implicitWidth: armed ? 52 : 30; danger: true; confirm: true; onClicked: ai.deleteSkill(modelData.id) }
                            }
                        }
                    }
                    Btn { visible: !av.teaching; text: "teach a skill"; glyph: "+"; onClicked: { av.teaching = true; av.skillErr = ""; skName.forceActiveFocus() } }
                    Column {
                        visible: av.teaching
                        width: parent.width; spacing: 6
                        Field { id: skName; width: parent.width; placeholderText: "name — e.g. Work time" }
                        Field { id: skTrig; width: parent.width; placeholderText: "also triggered by — e.g. lets work, office mode" }
                        Field { id: skHow; width: parent.width; placeholderText: "what to do — open code, focus mode, play music, volume 30" }
                        Field { id: skDaily; width: parent.width; placeholderText: "run every day at (optional) — 09:30" }
                        Text { visible: av.skillErr !== ""; width: parent.width; text: av.skillErr; color: c.red; wrapMode: Text.Wrap; font.family: c.sans; font.pixelSize: 11 }
                        Row {
                            spacing: 6
                            Btn { text: "Save skill"; active: true; onClicked: {
                                av.skillErr = ai.addSkill(skName.text, skTrig.text, skHow.text, skDaily.text)
                                if (av.skillErr === "") { av.teaching = false; skName.text = skTrig.text = skHow.text = skDaily.text = ""; win.say("✓  skill learned") }
                            } }
                            Btn { text: "Cancel"; onClicked: av.teaching = false }
                        }
                    }

                    // knowledge
                    SecHead { title: "KNOWLEDGE"; n: av.br.knowledge.length; hint: "files it reads before answering" }
                    Repeater {
                        model: av.br.knowledge
                        Row2 { required property var modelData; text: modelData.name + "   ·   " + modelData.files + " file(s), " + modelData.chunks + " passages"; sub: modelData.path
                               onRemove: ai.removeKnowledge(modelData.id) }
                    }
                    Row {
                        spacing: 6
                        Btn { text: "file"; glyph: "+"; onClicked: ai.pick("file") }
                        Btn { text: "folder"; glyph: "+"; onClicked: ai.pick("folder") }
                    }
                    Text { width: parent.width; wrapMode: Text.Wrap; color: c.faint; font.family: c.sans; font.pixelSize: 10; lineHeight: 1.3; topPadding: 6
                           text: "PDF, Word, Markdown, text, code. Everything stays on this laptop. Small local models can't be retrained here, so this is how it learns." }
            }
        }
    }

    Shortcut { sequence: "Ctrl+B"; enabled: av.active; onActivated: av.toggleBrain() }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: av.active; onActivated: av.newChat() }

    // ════ PIN PROMPT ════
    Rectangle {
        id: pinBox
        anchors.fill: parent
        visible: av.askingPin
        color: Qt.rgba(0.02, 0.04, 0.06, 0.82); radius: 14
        property bool setting: false
        property string err: ""
        function start() {
            setting = !ai.hasPin(); err = ""; pin1.text = ""; pin2.text = ""
            Qt.callLater(() => pin1.forceActiveFocus())
        }
        function submit() {
            if (wait.running) return
            if (setting) {
                if (pin1.text.length < 4) { err = "Use at least 4 characters"; return }
                if (pin1.text !== pin2.text) { err = "PINs don't match"; pin2.text = ""; pin2.forceActiveFocus(); return }
                if (ai.setPin("", pin1.text)) { av.askingPin = false; av.unlocked = true; win.say("◈  PIN set. Ctrl+B opens her brain") }
                return
            }
            if (ai.checkPin(pin1.text)) { av.askingPin = false; av.unlocked = true }
            else { err = "Wrong PIN"; pin1.text = ""; wait.start() }
        }
        function close() { av.askingPin = false; av.focusInput() }
        Timer { id: wait; interval: 1500 }
        MouseArea { anchors.fill: parent; onClicked: pinBox.close() }
        Rectangle {
            anchors.centerIn: parent
            width: 340; height: pcol.height + 44; radius: 18
            color: c.panel; border.width: 1; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.4)
            MouseArea { anchors.fill: parent }
            Column {
                id: pcol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 22 }
                spacing: 12
                Text { text: "◈  BRAIN"; color: c.cyan; font.family: c.sans; font.pixelSize: 12; font.weight: Font.DemiBold; font.letterSpacing: 2.5 }
                Text { width: parent.width; wrapMode: Text.Wrap; color: c.muted; font.family: c.sans; font.pixelSize: 12; lineHeight: 1.3
                       text: pinBox.setting ? "Set a PIN. Only someone with it can open her name, personality, memories and files."
                                            : "Enter your PIN." }
                Field { id: pin1; width: parent.width; echoMode: TextInput.Password; placeholderText: pinBox.setting ? "new PIN" : "PIN"
                        enabled: !wait.running
                        onAccepted: pinBox.setting ? pin2.forceActiveFocus() : pinBox.submit()
                        Keys.onEscapePressed: pinBox.close(); Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true } }
                Field { id: pin2; visible: pinBox.setting; width: parent.width; echoMode: TextInput.Password; placeholderText: "repeat PIN"
                        onAccepted: pinBox.submit(); Keys.onEscapePressed: pinBox.close()
                        Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true } }
                Text { visible: pinBox.err !== ""; text: pinBox.err; color: c.red; font.family: c.sans; font.pixelSize: 12 }
                Row {
                    spacing: 8
                    Btn { text: pinBox.setting ? "Set PIN" : "Unlock"; active: true; onClicked: pinBox.submit() }
                    Btn { text: "Cancel"; onClicked: pinBox.close() }
                }
            }
        }
    }

    // ── small local components ──
    component Orb: Item {
        id: orb
        property real size: 30
        property bool live: false
        readonly property bool anim: live && visible && av.active && !cfg.reduceMotion      // never animate off-screen: idle = zero redraws
        width: size; height: size
        Rectangle {                                                    // pulse ring while she works
            anchors.centerIn: parent; width: orb.size; height: orb.size; radius: width / 2
            color: "transparent"; border.width: 2; border.color: c.cyan; opacity: 0
            visible: orb.live
            SequentialAnimation on scale { running: orb.anim; loops: Animation.Infinite; NumberAnimation { from: 1; to: 1.7; duration: 1200; easing.type: Easing.OutCubic } }
            SequentialAnimation on opacity { running: orb.anim; loops: Animation.Infinite; NumberAnimation { from: 0.6; to: 0; duration: 1200; easing.type: Easing.OutCubic } }
        }
        Rectangle {
            anchors.fill: parent; radius: width / 2
            gradient: Gradient {
                GradientStop { position: 0; color: c.cyan }
                GradientStop { position: 1; color: av.violet }
            }
            rotation: orb.live ? 0 : 0
            RotationAnimator on rotation { running: orb.anim; from: 0; to: 360; duration: 2400; loops: Animation.Infinite }
        }
        Rectangle { x: orb.size * 0.22; y: orb.size * 0.16; width: orb.size * 0.34; height: orb.size * 0.22; radius: height / 2; color: "#ffffff"; opacity: 0.35 }
    }
    component IconBtn: Rectangle {
        id: ib
        property string glyph
        property string tip: ""
        property bool small: false
        signal clicked()
        width: small ? 26 : 32; height: width; radius: width / 2
        color: ibMa.pressed ? Qt.rgba(1, 1, 1, 0.12) : ibMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
        Behavior on color { ColorAnimation { duration: 100 } }
        scale: ibMa.pressed ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: 90 } }
        Text { anchors.centerIn: parent; text: ib.glyph; color: ibMa_hh.hovered ? c.ice : c.muted; font.pixelSize: ib.small ? 12 : 15 }
        HoverHandler { id: ibMa_hh }
        MouseArea { id: ibMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.clicked() }
        ToolTip.visible: tip !== "" && ibMa_hh.hovered; ToolTip.delay: 600; ToolTip.text: tip
    }
    component Pill: Rectangle {
        id: pl
        property string text
        property string tip: ""
        property bool hot: false
        property color hotColor: c.cyan
        signal clicked()
        width: plt.implicitWidth + 26; height: 30; radius: 15
        color: hot ? Qt.rgba(hotColor.r, hotColor.g, hotColor.b, plMa_hh.hovered ? 0.2 : 0.12) : plMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(1, 1, 1, 0.03)
        border.width: 1; border.color: hot ? Qt.rgba(hotColor.r, hotColor.g, hotColor.b, 0.5) : plMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.14) : c.line
        Behavior on color { ColorAnimation { duration: 70 } }
        scale: plMa.pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 90 } }
        Text { id: plt; anchors.centerIn: parent; text: pl.text; color: pl.hot ? pl.hotColor : plMa_hh.hovered ? c.ice : c.soft; font.family: c.sans; font.pixelSize: 12 }
        HoverHandler { id: plMa_hh }
        MouseArea { id: plMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pl.clicked() }
        ToolTip.visible: tip !== "" && plMa_hh.hovered; ToolTip.delay: 700; ToolTip.text: tip
    }
    component FileTile: Rectangle {
        id: ft
        property var file: ({})
        property bool removable: false
        signal remove()
        width: file.image ? 120 : Math.min(ftCol.implicitWidth + 50, 260); height: file.image ? 90 : 46
        radius: 11; color: c.base; border.width: 1; border.color: ftMa_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : c.line
        clip: true
        Image { visible: !!ft.file.image; anchors { fill: parent; margins: 1 } source: ft.file.image ? "file://" + ft.file.path : ""
                fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 240 }
        Text { visible: !ft.file.image; x: 12; anchors.verticalCenter: parent.verticalCenter; text: "▤"; color: c.cyan; font.pixelSize: 18 }
        Column {
            id: ftCol
            visible: !ft.file.image
            x: 38; anchors.verticalCenter: parent.verticalCenter; spacing: 2
            Text { text: ft.file.name || ""; color: c.soft; font.family: c.sans; font.pixelSize: 12; width: Math.min(implicitWidth, 200); elide: Text.ElideMiddle }
            Text { text: ft.file.size || "document"; color: c.faint; font.family: c.mono; font.pixelSize: 10 }
        }
        HoverHandler { id: ftMa_hh }
        MouseArea { id: ftMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: Qt.openUrlExternally("file://" + ft.file.path) }
        Rectangle {
            visible: ft.removable
            anchors { right: parent.right; top: parent.top; margins: 4 }
            width: 20; height: 20; radius: 10; color: xMa_hh.hovered ? c.red : Qt.rgba(0, 0, 0, 0.65)
            Text { anchors.centerIn: parent; text: "✕"; color: "#fff"; font.pixelSize: 9 }
            HoverHandler { id: xMa_hh }
            MouseArea { id: xMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ft.remove() }
        }
    }
    component SecHead: Row {
        property string title
        property string hint: ""
        property int n: -1
        spacing: 8; topPadding: 6
        Text { text: parent.title; color: c.soft; font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 2 }
        Text { visible: parent.n >= 0; text: parent.n; color: c.cyan; font.family: c.mono; font.pixelSize: 10; font.bold: true }
        Text { text: parent.hint; color: c.faint; font.family: c.sans; font.pixelSize: 10 }
    }
    component Row2: Rectangle {
        id: r2
        property string text
        property string sub: ""
        signal remove()
        width: bcol.width; height: r2c.height + 14; radius: 9
        color: r2Ma.hovered ? c.raised : "transparent"
        HoverHandler { id: r2Ma }
        Column {
            id: r2c
            x: 10; y: 7; width: parent.width - 50; spacing: 2
            Text { width: parent.width; text: r2.text; color: c.soft; wrapMode: Text.Wrap; font.family: c.sans; font.pixelSize: 12; textFormat: Text.PlainText }
            Text { visible: r2.sub !== ""; width: parent.width; text: r2.sub; color: c.faint; elide: Text.ElideMiddle; font.family: c.mono; font.pixelSize: 10 }
        }
        Btn { anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
              visible: r2Ma.hovered || armed; glyph: "✕"; fontSize: 9; implicitHeight: 24; implicitWidth: armed ? 52 : 24; danger: true; confirm: true
              onClicked: r2.remove() }
    }
    component Field: TextField {
        height: 34
        placeholderTextColor: c.faint; color: c.ice; font.family: c.sans; font.pixelSize: 12
        background: Rectangle { radius: 9; color: c.base; border.width: 1; border.color: parent.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : c.line }
    }
}
