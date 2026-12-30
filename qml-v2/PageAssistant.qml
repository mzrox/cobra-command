// Assistant — a local agent with presence: chats column · conversation (markdown, mission-log steps, approvals) ·
// instrument composer · PIN-locked Brain drawer. Sub-files: Assistant*.qml.
import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Effects

Item {
    id: av
    objectName: "assistantPage"
    // token cache: reading the `t` context map is slow (it is converted on every access), so read it once
    property bool active: false

    // ── state ─────────────────────────────────────────────────────────────
    property string sid: ""
    property var br: ({instructions: "", name: "COBRA", about: "", memories: [], skills: [], knowledge: [], model: "", local: true, autonomy: "ask"})
    property var modelList: []
    property string streamText: ""
    property bool busy: false
    property string status: ""
    property string busySid: ""                           // chat the running reply belongs to ("" = unknown)
    property bool unlocked: false
    property bool askingPin: false
    property bool chatsOpen: true
    property var attach: []                               // files waiting to be sent: {path, name, image, size}
    property var expanded: ({})                           // tool steps you opened (keyed by message time)
    property int lastA: -1
    property int sessCount: 0
    property string team: ""                              // team this chat is handed to ("" = just her)
    property var teamList: []
    property bool teamsOpen: false
    readonly property string teamName: { const x = teamList.find(q => q.id === team); return x ? x.name : "" }
    function reloadTeams() { teamList = JSON.parse(ai.teams()); team = sid ? ai.sessionTeam(sid) : ""
                             if (team !== "" && !teamList.some(q => q.id === team)) team = "" }
    function setTeam(id) {
        if (sid === "" && !guarded(() => { sid = ai.newSession() })) return
        ai.setSessionTeam(sid, id); team = id; reloadTeams(); composer.focusInput()
    }
    function openTeamMenu(item) { reloadTeams(); teamMenu.openAt(item) }
    readonly property string herName: br.name || "COBRA"
    readonly property bool waiting: busy && status === "waiting for you"
    readonly property bool liveHere: busy && (busySid === "" || busySid === sid)
    ListModel { id: sessM }
    ListModel { id: msgM }
    property alias sessModel: sessM
    property alias msgModel: msgM

    // ── data ──────────────────────────────────────────────────────────────
    property string _sessRaw: ""
    property string _msgRaw: ""
    property string _brRaw: ""
    property var _sess: []
    property string _pendingStream: ""
    function syncModel(model, rows) {                     // update rows in place: delegates, hover and scroll survive
        for (let i = 0; i < rows.length; i++) {
            if (i < model.count) {
                const cur = model.get(i)
                for (const k in rows[i]) if (cur[k] !== rows[i][k]) model.setProperty(i, k, rows[i][k])
            } else model.append(rows[i])
        }
        if (model.count > rows.length) model.remove(rows.length, model.count - rows.length)
    }
    function syncSessions() {
        const q = chats.filter.trim().toLowerCase()
        syncModel(sessM, _sess.filter(s => q === "" || s.title.toLowerCase().indexOf(q) >= 0)
                              .map(s => ({sid: s.id, name: s.title, sub: s.ago + " · " + s.count + (s.count === 1 ? " message" : " messages")})))
    }
    function reloadSessions() {
        const j = ai.sessions()
        if (j !== _sessRaw) { _sessRaw = j; _sess = JSON.parse(j); sessCount = _sess.length; syncSessions() }
        if (sid === "" || !_sess.some(s => s.id === sid)) sid = _sess.length ? _sess[0].id : ""
    }
    function reloadMsgs() {
        const j = sid ? ai.messages(sid) : "[]"
        if (j === _msgRaw) return
        _msgRaw = j
        const ms = JSON.parse(j)
        let la = -1
        const rows = ms.map((m, i) => {
            if (m.role === "assistant") la = i
            const p = i > 0 ? (ms[i - 1].kind === "note" ? "note" : ms[i - 1].role) : ""
            return {j: JSON.stringify(m), prev: p}
        })
        lastA = la
        chat.programmatic = true
        syncModel(msgM, rows)
        chat.programmatic = false
        chat.toEnd()
    }
    function reloadBrain() { const j = ai.brain(); if (j !== _brRaw) { _brRaw = j; br = JSON.parse(j) } }
    function reloadAll() { reloadSessions(); reloadMsgs(); reloadBrain(); reloadTeams() }

    // ── actions ───────────────────────────────────────────────────────────
    function open(s) {
        if (s === sid) { composer.focusInput(); return }
        sid = s; streamText = ""; expanded = ({}); chat.follow = true
        composer.focusInput()
    }
    function guarded(f) {                                 // backend writes can refuse (e.g. vault locked): say so, don't break the UI
        try { f(); return true } catch (e) { win.say("!  Couldn't save the chat — is the vault locked?"); console.warn("assistant:", e); return false }
    }
    function newChat() {
        if (sid !== "" && msgM.count === 0) { composer.focusInput(); return }   // already on an empty chat
        guarded(() => open(ai.newSession()))
    }
    function send() {
        const s = composer.input.text.trim()
        if (s === "" && attach.length === 0) return
        if (sid === "" && !guarded(() => { sid = ai.newSession() })) return
        chat.follow = true
        busySid = sid
        if (!guarded(() => ai.sendWith(sid, s, JSON.stringify(attach.map(a => a.path))))) return
        composer.input.text = ""; attach = []
    }
    function retry() { busySid = sid; chat.follow = true; guarded(() => ai.retry(sid)) }
    function addFile(pathOrUrl) {
        const j = ai.fileInfo(pathOrUrl)
        if (j === "") return
        const f = JSON.parse(j)
        if (!attach.some(a => a.path === f.path)) attach = attach.concat([f])
    }
    function copy(s) { sys.copy(s); win.say("Copied") }
    function editResend(s) { composer.setText(s) }
    function lastUserText() {
        for (let i = msgM.count - 1; i >= 0; i--) { const m = JSON.parse(msgM.get(i).j); if (m.role === "user") return m.content || "" }
        return ""
    }
    function toggleExpanded(k) { const e = Object.assign({}, expanded); e[k] = !e[k]; expanded = e }
    function toggleBrain() { if (unlocked) closeBrain(); else askingPin = true }
    function closeBrain() { unlocked = false; askingPin = false; composer.focusInput() }
    function prettyModel(n) {
        if (!n) return ""
        return n === "claude" ? "Claude" : n.replace(":latest", "").replace("huihui_ai/", "").replace("-abliterated", " uncensored")
    }
    readonly property string modelName: br.local ? prettyModel((br.model || "").split(" · ")[1] || "") : "Claude"
    readonly property var statusInfo: {
        if (!busy) return {label: "Ready", detail: ""}
        const s = status || "thinking"
        const known = {"thinking": "Thinking", "waiting for you": "Waiting for you", "looking at the image": "Looking at the image"}
        if (known[s]) return {label: known[s], detail: ""}
        let m = s.match(/^working · step (\d+)/)
        if (m) return {label: "Working · step " + m[1], detail: ""}
        if (s.startsWith("still reading")) return {label: "Still reading", detail: "big messages and pictures take a minute"}
        return {label: "Running", detail: s.replace(/^\$\s*/, "")}
    }

    onActiveChanged: {
        voice.setComposer(active)
        if (!active) { unlocked = false; askingPin = false; modelMenu.close(); teamMenu.close(); teamsOpen = false; return }
        reloadAll()
        if (modelList.length === 0) ai.modelsAsync()
        if (_pendingStream !== "") { streamText = _pendingStream; _pendingStream = "" }
        ai.warm()
        composer.focusInput()
    }
    onSidChanged: { _msgRaw = ""; reloadMsgs(); reloadTeams() }
    Component.onCompleted: reloadAll()

    Connections {
        target: ai
        function onChanged() { if (av.active) { av.reloadSessions(); av.reloadBrain() } }
        function onMessagesChanged(s) { if (s === av.sid && av.active) { av.streamText = ""; av.reloadMsgs() } }
        function onStream(s, txt) {
            if (txt !== "") av.busySid = s
            if (s !== av.sid) return
            if (!av.active) { av._pendingStream = txt; return }
            av.streamText = txt; chat.toEnd()
        }
        function onBusyChanged(b) { av.busy = b; if (!b) { av.busySid = ""; av._pendingStream = "" } else chat.toEnd() }
        function onStatusChanged(s) { av.status = s }
        function onToast(s) { win.say(s) }
        function onModelsReady(json) { av.modelList = JSON.parse(json) }
        function onFilesPicked(json) { JSON.parse(json).forEach(p => av.addFile(p)); composer.focusInput() }
    }
    Connections {
        target: win
        function onFocusRequested(v) { if (v === "ai") Qt.callLater(composer.focusInput) }
        function onFlushRequested() { brain.flush() }
    }
    Shortcut { sequence: "Ctrl+B"; enabled: av.active; onActivated: av.toggleBrain() }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: av.active; onActivated: av.newChat() }

    // ── header ────────────────────────────────────────────────────────────
    Item {
        id: header
        x: 36; y: 28; width: parent.width - 72; height: 56
        AssistantCore {
            id: hcore
            size: 48
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            live: av.busy; waiting: av.waiting; canAnimate: av.active
        }
        Column {
            anchors { left: hcore.right; leftMargin: 16; right: actions.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 4
            Text { width: parent.width; text: av.herName; color: t.ink; elide: Text.ElideRight
                   font.family: t.sans; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
            Row {
                width: parent.width; spacing: 8
                Item {
                    width: 8; height: 8; anchors.verticalCenter: parent.verticalCenter
                    readonly property color c: av.waiting ? t.warning : av.busy ? t.accent : t.success
                    Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: Qt.alpha(parent.c, av.busy ? .25 : .16) }
                    Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: parent.c }
                }
                Text { id: stl; text: av.statusInfo.label; color: av.waiting ? t.warning : av.busy ? t.ink : t.ink3
                       font.family: t.sans; font.pixelSize: t.fsBody; font.weight: av.busy ? Font.Medium : Font.Normal
                       anchors.verticalCenter: parent.verticalCenter }
                Text { text: av.statusInfo.detail !== "" ? av.statusInfo.detail
                             : (av.busy ? "" : "on this laptop · " + av.sessCount + (av.sessCount === 1 ? " chat" : " chats"))
                       visible: text !== ""
                       width: Math.max(0, parent.width - stl.width - 30)
                       color: t.ink3; elide: Text.ElideRight
                       font.family: av.statusInfo.detail !== "" ? t.mono : t.sans; font.pixelSize: av.statusInfo.detail !== "" ? t.fsSmall : t.fsBody
                       anchors.verticalCenter: parent.verticalCenter }
            }
        }
        Row {
            id: actions
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8
            AssistantPill {
                id: modelPill
                icon: "cpu"; value: av.modelName || "model"; chevron: true; tip: "Model"; maxValue: av.width < 900 ? 96 : 150
                anchors.verticalCenter: parent.verticalCenter
                onClicked: { ai.modelsAsync(); modelMenu.openAt(modelPill) }
            }
            AssistantPill {
                readonly property bool full: av.br.autonomy === "full"
                icon: full ? "zap" : "shield-check"; text: full ? "Full auto" : "Asks first"; tone: full ? "warning" : "neutral"
                tip: full ? "Runs everything without asking — click to ask before risky actions" : "Asks before rm, sudo, kill, shutdown… — click for full auto"
                anchors.verticalCenter: parent.verticalCenter
                onClicked: ai.setAutonomy(full ? "ask" : "full")
            }
            Rectangle { width: 1; height: 20; color: t.line; anchors.verticalCenter: parent.verticalCenter }
            UiIconButton { icon: av.unlocked ? "lock-open" : "brain"; active: av.unlocked; tip: "Brain  (Ctrl+B)"; anchors.verticalCenter: parent.verticalCenter
                           onClicked: av.toggleBrain() }
            UiIconButton { icon: av.chatsOpen ? "panel-left-close" : "panel-left-open"; tip: av.chatsOpen ? "Hide chats" : "Show chats"
                           anchors.verticalCenter: parent.verticalCenter; onClicked: av.chatsOpen = !av.chatsOpen }
            UiButton { text: av.width < 860 ? "" : "New chat"; icon: "square-pen"; size: "sm"; anchors.verticalCenter: parent.verticalCenter
                       onClicked: av.newChat() }
        }
    }

    // ── chats column ──────────────────────────────────────────────────────
    AssistantChats {
        id: chats
        page: av
        visible: av.chatsOpen
        anchors { left: parent.left; leftMargin: 36; top: header.bottom; topMargin: 24; bottom: parent.bottom; bottomMargin: 24 }
        width: av.width < 900 ? 196 : 232
    }
    Rectangle {
        visible: av.chatsOpen
        anchors { left: chats.right; leftMargin: 16; top: chats.top; bottom: chats.bottom }
        width: 1; color: t.line
    }

    // ── conversation ──────────────────────────────────────────────────────
    Item {
        id: stage
        anchors { left: av.chatsOpen ? chats.right : parent.left; leftMargin: av.chatsOpen ? 17 : 0
                  right: parent.right; top: header.bottom; topMargin: 12; bottom: parent.bottom }
        readonly property real colW: Math.min(width - 72, 760)
        readonly property real colX: Math.round((width - colW) / 2)

        ListView {
            id: chat
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: composer.top; bottomMargin: 14 }
            clip: true
            spacing: 0
            topMargin: 12; bottomMargin: 20
            model: msgM
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600; maximumFlickVelocity: 4200
            cacheBuffer: 1600
            C.ScrollBar.vertical: UiScrollBar {}
            // stick to the bottom only while you're at the bottom; scroll up and it leaves you alone
            property bool follow: true
            property bool programmatic: false
            function toEnd(force) {
                if (force) follow = true
                if (!follow) return
                Qt.callLater(() => { programmatic = true; positionViewAtEnd(); programmatic = false })
            }
            readonly property bool nearEnd: contentY + height >= originY + contentHeight - 48
            onContentYChanged: if (!programmatic && (moving || dragging || flicking || (C.ScrollBar.vertical && C.ScrollBar.vertical.pressed))) follow = nearEnd
            onMovementEnded: follow = nearEnd
            onContentHeightChanged: if (follow && !moving && !dragging) toEnd()       // delegates settle / stream grows

            delegate: Item {
                id: dl
                required property string j
                required property string prev
                required property int index
                width: ListView.view.width
                height: am.implicitHeight
                AssistantMessage {
                    id: am
                    x: stage.colX; width: stage.colW
                    msg: JSON.parse(dl.j)
                    prevRole: dl.prev
                    idx: dl.index
                    page: av
                }
            }

            footer: Item {                                // her live reply
                width: chat.width
                readonly property bool on: av.liveHere || (av.streamText !== "" && av.busy)
                height: on ? live.height + 22 : 10
                Column {
                    id: live
                    visible: parent.on
                    x: stage.colX; y: 18; width: stage.colW
                    spacing: 10
                    Row {
                        spacing: 10
                        AssistantCore { size: 22; live: av.busy; waiting: av.waiting; canAnimate: av.active && parent.parent.parent.visible
                                        anchors.verticalCenter: parent.verticalCenter }
                        Text { text: av.statusInfo.label; color: av.waiting ? t.warning : t.ink2; font.family: t.sans; font.pixelSize: t.fsBody
                               font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                        Text { visible: av.statusInfo.detail !== ""; text: av.statusInfo.detail; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall
                               width: Math.min(implicitWidth, stage.colW - 220); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                    }
                    AssistantMarkdown {
                        visible: av.streamText !== ""
                        width: parent.width
                        content: av.streamText; streaming: true; sid: av.sid
                    }
                    UiButton { visible: av.streamText !== ""; text: "Copy so far"; icon: "copy"; variant: "ghost"; size: "sm"
                               onClicked: av.copy(av.streamText) }
                }
            }
        }

        // empty state: the core + one question + suggestions
        Loader {
            active: msgM.count === 0 && !av.liveHere
            anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: chat.verticalCenter; verticalCenterOffset: -8 }
            width: Math.min(stage.colW, 560)
            sourceComponent: Column {
            width: parent ? parent.width : 0
            spacing: 0
            AssistantCore { anchors.horizontalCenter: parent.horizontalCenter; size: 76; canAnimate: false }
            Item { width: 1; height: 22 }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "What should I do?"
                   color: t.ink; font.family: t.sans; font.pixelSize: t.fsDisplay; font.weight: Font.DemiBold; font.letterSpacing: -0.4 }
            Item { width: 1; height: 8 }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeight: 1.3
                   text: av.herName + " runs on this laptop and can act: run commands, edit files, search the web, control your desktop. Attach files with the paperclip, or drop them here."
                   color: t.ink3; font.family: t.sans; font.pixelSize: t.fsBody }
            Item { width: 1; height: 22 }
            Grid {
                id: sugg
                anchors.horizontalCenter: parent.horizontalCenter
                columns: parent.width >= 480 ? 2 : 1
                columnSpacing: 8; rowSpacing: 8
                readonly property real cw: columns === 2 ? (parent.width - 8) / 2 : parent.width
                Repeater {
                    model: [["hard-drive", "What's eating my disk space?"], ["folder", "Tidy Downloads by file type"],
                            ["globe", "What's new in KDE Plasma?"], ["volume-2", "Volume 30 and play music"]]
                    Rectangle {
                        id: sc
                        required property var modelData
                        width: sugg.cw; height: 40; radius: t.r2
                        color: scm.pressed ? Qt.alpha(t.ink, .09) : sch.hovered ? Qt.alpha(t.ink, .06) : Qt.alpha(t.ink, .03)
                        border.width: 1; border.color: sch.hovered ? t.lineStrong : t.line
                        Behavior on color { ColorAnimation { duration: t.fast } }
                        UiIcon { id: si; x: 12; anchors.verticalCenter: parent.verticalCenter; name: sc.modelData[0]; size: 14; color: sch.hovered ? t.accent : t.ink3 }
                        Text { anchors { left: si.right; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                               text: sc.modelData[1]; color: sch.hovered ? t.ink : t.ink2; elide: Text.ElideRight; font.family: t.sans; font.pixelSize: t.fsBody }
                        HoverHandler { id: sch; cursorShape: Qt.PointingHandCursor }
                        MouseArea { id: scm; anchors.fill: parent; onClicked: composer.setText(sc.modelData[1]) }
                    }
                }
            }
        }
        }

        // ↓ back to the latest
        Item {
            id: jump
            readonly property bool shown: !chat.follow && msgM.count > 0
            anchors { horizontalCenter: chat.horizontalCenter; bottom: composer.top; bottomMargin: 16 }
            width: jr.implicitWidth + 28; height: 30
            opacity: shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: t.med } }
            RectangularShadow { anchors.fill: jb; radius: jb.radius; blur: 20; offset.y: 6; color: Qt.alpha("black", .4) }
            Rectangle { id: jb; anchors.fill: parent; radius: 15; color: jh.hovered ? Qt.lighter(t.overlay, 1.15) : t.overlay
                        border.width: 1; border.color: av.busy ? Qt.alpha(t.accent, .5) : t.lineStrong }
            Row {
                id: jr; anchors.centerIn: parent; spacing: 6
                UiIcon { name: "arrow-down"; size: 13; color: av.busy ? t.accent : t.ink2; anchors.verticalCenter: parent.verticalCenter }
                Text { text: av.busy ? "New reply" : "Latest"; color: t.ink; font.family: t.sans; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            }
            HoverHandler { id: jh; cursorShape: Qt.PointingHandCursor }
            MouseArea { anchors.fill: parent; enabled: jump.shown; onClicked: chat.toEnd(true) }
        }

        AssistantComposer {
            id: composer
            page: av
            x: stage.colX; width: stage.colW
            anchors { bottom: parent.bottom; bottomMargin: 24 }
        }

        // drop files anywhere on the conversation
        DropArea {
            id: drop
            anchors.fill: parent
            onDropped: (d) => { if (d.hasUrls) { d.urls.forEach(u => av.addFile(u.toString())); d.accept(Qt.CopyAction) } }
        }
        Rectangle {
            anchors { fill: parent; margins: 12; bottomMargin: 20 }
            visible: drop.containsDrag
            radius: t.r3; color: Qt.alpha(t.accent, .06)
            border.width: 1; border.color: Qt.alpha(t.accent, .45)
            UiBrackets { inset: 6; len: 12; tone: t.accent }
            Column {
                anchors.centerIn: parent; spacing: 10
                UiIcon { anchors.horizontalCenter: parent.horizontalCenter; name: "paperclip"; size: 22; color: t.accent }
                Text { text: "Drop to attach"; color: t.ink; font.family: t.sans; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold }
            }
        }
    }

    // ── model menu ────────────────────────────────────────────────────────
    C.Popup {
        id: modelMenu
        padding: 6; width: 320; modal: false; focus: true
        closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
        function openAt(item) {
            const p = item.mapToItem(av, item.width - width, item.height + 6)
            x = Math.max(8, p.x); y = p.y; open()
        }
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: t.med; easing.type: Easing.OutQuart } }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: t.fast } }
        background: Item {
            RectangularShadow { anchors.fill: mbg; radius: mbg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
            Rectangle { id: mbg; anchors.fill: parent; radius: t.r3; color: t.overlay; border.width: 1; border.color: t.lineStrong }
        }
        contentItem: Column {
            spacing: 1
            Text { text: "Model"; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; leftPadding: 10; topPadding: 4; bottomPadding: 6 }
            Repeater {
                model: av.modelList.concat([{name: "claude", size: "cloud · uses tokens"}])
                UiRow {
                    required property var modelData
                    readonly property bool on: modelData.name === "claude" ? !av.br.local : (!!av.br.local && (av.br.model || "").indexOf(modelData.name) >= 0)
                    width: modelMenu.availableWidth; dense: true
                    icon: on ? "check" : (modelData.name === "claude" ? "cloud" : "cpu")
                    iconColor: on ? t.accent : t.ink3
                    title: av.prettyModel(modelData.name); mono: true
                    meta: modelData.size || ""
                    selected: on
                    onClicked: { modelMenu.close(); if (!on) ai.setModel(modelData.name) }
                }
            }
            Text { visible: av.modelList.length === 0; text: "Looking for local models…"; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall
                   leftPadding: 10; topPadding: 6; bottomPadding: 4 }
        }
    }

    // ── team menu: hand this chat to a team ───────────────────────────────
    C.Popup {
        id: teamMenu
        padding: 6; width: 300; modal: false; focus: true
        closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutside
        function openAt(item) {
            const p = item.mapToItem(av, 0, -height - 8)
            x = Math.max(8, p.x); y = Math.max(8, p.y); open()
        }
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: t.med; easing.type: Easing.OutQuart } }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: t.fast } }
        background: Item {
            RectangularShadow { anchors.fill: tbg; radius: tbg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
            Rectangle { id: tbg; anchors.fill: parent; radius: t.r3; color: t.overlay; border.width: 1; border.color: t.lineStrong }
        }
        contentItem: Column {
            spacing: 1
            Text { text: "Who works on this chat"; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; leftPadding: 10; topPadding: 4; bottomPadding: 6 }
            UiRow { width: teamMenu.availableWidth; dense: true; icon: av.team === "" ? "check" : "sparkles"
                    iconColor: av.team === "" ? t.accent : t.ink3; title: "Just " + av.herName; selected: av.team === ""
                    onClicked: { teamMenu.close(); av.setTeam("") } }
            Repeater {
                model: av.teamList
                UiRow {
                    required property var modelData
                    width: teamMenu.availableWidth; dense: true
                    icon: av.team === modelData.id ? "check" : "users"; iconColor: av.team === modelData.id ? t.accent : t.ink3
                    title: modelData.name; meta: modelData.members.length + " members"
                    selected: av.team === modelData.id
                    onClicked: { teamMenu.close(); av.setTeam(modelData.id) }
                }
            }
            Rectangle { width: teamMenu.availableWidth; height: 1; color: t.line }
            UiRow { width: teamMenu.availableWidth; dense: true; icon: "settings-2"; iconColor: t.ink3; title: "Manage teams…"
                    onClicked: { teamMenu.close(); av.teamsOpen = true } }
        }
    }
    property bool _teamsUsed: false
    onTeamsOpenChanged: if (teamsOpen) _teamsUsed = true
    Loader {
        anchors.fill: parent
        z: 10
        active: av._teamsUsed
        sourceComponent: AssistantTeams {
            page: av
            open: av.teamsOpen
            onCloseRequested: { av.teamsOpen = false; av.reloadTeams(); composer.focusInput() }
        }
    }

    // ── Brain drawer + PIN gate ───────────────────────────────────────────
    // created on first use (the drawer exists before it unlocks, so it can slide in)
    property bool _brainUsed: false
    onAskingPinChanged: if (askingPin) _brainUsed = true
    Loader {
        id: brain
        anchors.fill: parent
        z: 10
        active: av._brainUsed
        function flush() { if (item) item.flush() }
        sourceComponent: AssistantBrain {
            page: av
            open: av.unlocked
            onCloseRequested: av.closeBrain()
        }
    }
    Loader {
        anchors.fill: parent
        z: 11
        active: av._brainUsed
        sourceComponent: AssistantPinGate {
            open: av.askingPin
            onUnlocked: { av.askingPin = false; av.unlocked = true }
            onCancelled: { av.askingPin = false; composer.focusInput() }
        }
    }
}
