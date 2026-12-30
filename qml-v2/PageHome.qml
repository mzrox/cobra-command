// Home — today at a glance: greeting + clock, today's tasks, focus instrument, systems column, quick controls, media, launch.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C

Item {
    id: home
    property bool active: false

    // data
    property var bd: ({})
    property var fs: ({})
    property var freq: []
    property var recent: []
    property real now: Date.now()
    function reload() {
        bd = JSON.parse(brief.data() || "{}")
        fs = JSON.parse(pomo.state())
        const f = search.frequent(); if (f !== _f) { _f = f; freq = JSON.parse(f) }
        const r = sys.recent(); if (r !== _r) { _r = r; recent = JSON.parse(r) }
        now = Date.now()
    }
    property string _f: ""
    property string _r: ""
    property string place: places.currentName()            // Settings › Places: the mode you're in (from the Wi-Fi)
    Connections { target: places; function onChanged() { home.place = places.currentName() } }
    property var waits: []                                  // client jobs "waiting on them" for 3+ days (read when Home shows)
    function reloadWaits() { if (!clients.ready()) { clients.activate(); return } const w = clients.waiting(3); if (w !== _w) { _w = w; waits = JSON.parse(w) } }
    property string _w: ""
    Connections { target: clients; enabled: home.active; function onChanged() { home.reloadWaits() } }
    onActiveChanged: if (active) { brief.refresh(); reload(); reloadWaits() }
    Component.onCompleted: reload()
    Connections { target: brief; function onChanged() { home.bd = JSON.parse(brief.data() || "{}") } }
    Connections { target: pomo; function onChanged() { home.fs = JSON.parse(pomo.state()); home.now = Date.now() } }
    Timer { interval: home.fs.running ? 1000 : 30000; repeat: true; running: home.active; onTriggered: home.now = Date.now() }

    readonly property var todays: win.taskList.filter(x => !x.done && (x.section === "overdue" || x.section === "today"))
    readonly property var later: win.taskList.filter(x => !x.done && (x.section === "upcoming" || x.section === "someday"))
    function mmss(ms) { const s = Math.max(0, Math.round(ms / 1000)); return String(Math.floor(s / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0") }
    function greet() { const h = new Date(now).getHours(); return h < 5 ? "Good night" : h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening" }

    Flickable {
        id: fl
        anchors.fill: parent
        contentHeight: body.height + 56
        clip: true; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}

        Column {
            id: body
            x: 36; y: 28
            width: fl.width - 72
            spacing: 28

            // ── header: greeting + instrument clock ──
            Item {
                width: parent.width; height: 92
                Column {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    Text { text: (home.bd.greeting || home.greet()); color: t.ink; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
                    Row {
                        spacing: 10
                        Text { text: home.bd.date || Qt.formatDate(new Date(home.now), "dddd d MMMM"); color: t.ink3; font.pixelSize: t.fsBody }
                        Rectangle { width: 3; height: 3; radius: 1.5; color: t.ink4; anchors.verticalCenter: parent.verticalCenter; visible: wx.text !== "" }
                        Text { id: wx; text: home.bd.weather ? (typeof home.bd.weather === "string" ? home.bd.weather : (home.bd.weather.text || "")) : ""
                               color: t.ink3; font.pixelSize: t.fsBody; visible: text !== "" }
                        Rectangle { width: 3; height: 3; radius: 1.5; color: t.ink4; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: home.todays.length === 0 ? "Nothing due today" : home.todays.length + (home.todays.length === 1 ? " task due" : " tasks due")
                               color: home.todays.some(x => x.section === "overdue") ? t.warning : t.ink3; font.pixelSize: t.fsBody }
                        Rectangle { visible: home.place !== ""; width: 3; height: 3; radius: 1.5; color: t.ink4; anchors.verticalCenter: parent.verticalCenter }
                        Text { visible: home.place !== ""; text: home.place + " mode"; color: t.accent; font.pixelSize: t.fsBody }
                    }
                    Text { visible: !!home.bd.ai; width: Math.min(560, body.width - 260); text: home.bd.ai || ""; color: t.ink2
                           font.pixelSize: t.fsBody; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; topPadding: 2 }
                }
                Column {
                    anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                    spacing: 2
                    Text { anchors.right: parent.right; text: Qt.formatTime(new Date(home.now), "HH:mm"); color: t.ink
                           font.family: t.mono; font.pixelSize: 40; font.weight: Font.Light; font.features: { "tnum": 1 } }
                    Row {
                        anchors.right: parent.right; spacing: 8
                        Item { width: 8; height: 8; anchors.verticalCenter: parent.verticalCenter
                               Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: Qt.alpha(t.success, .18) }
                               Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: t.success } }
                        Text { text: "Local · " + Qt.formatDate(new Date(home.now), "ddd d MMM"); color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall }
                    }
                }
            }

            RowLayout {
                width: parent.width
                spacing: 36

                // ── left: today + focus + recent ──
                Column {
                    Layout.fillWidth: true; Layout.preferredWidth: 60; Layout.alignment: Qt.AlignTop
                    spacing: 28

                    Column {
                        width: parent.width; spacing: 10
                        UiSection {
                            width: parent.width; title: "Today"; count: home.todays.length ? String(home.todays.length) : ""
                            UiButton { text: "Planner"; icon: "arrow-up-right"; variant: "ghost"; size: "sm"; onClicked: win.go("organize") }
                        }
                        UiInput {
                            id: add; width: parent.width; icon: "plus"; placeholder: "Add a task — try “call Ahmed friday” or “r 5pm tea”"
                            onAccepted: {
                                const s = text.trim(); if (!s) return
                                const r = pim.capture(/^(r|n|t)\s/i.test(s) ? s : "t " + s)
                                if (r.startsWith("note:")) win.go(r); else if (r) win.say(r)
                                text = ""
                            }
                        }
                        Column {
                            width: parent.width; spacing: 1
                            Repeater {
                                model: home.todays.concat(home.later).slice(0, 7)
                                UiRow {
                                    id: tr
                                    required property var modelData
                                    width: parent.width; dense: true
                                    title: modelData.title
                                    meta: modelData.when || ""
                                    lead: Rectangle {
                                        anchors.centerIn: parent; width: 16; height: 16; radius: 8; color: chk.hovered ? Qt.alpha(t.accent, .15) : "transparent"
                                        border.width: 1.5; border.color: chk.hovered ? t.accent : tr.modelData.section === "overdue" ? t.warning : t.ink4
                                        HoverHandler { id: chk; cursorShape: Qt.PointingHandCursor }
                                        MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: pim.toggleTask(tr.modelData.id) }
                                    }
                                    UiBadge { visible: tr.modelData.section === "overdue"; text: "Overdue"; tone: "warning" }
                                }
                            }
                            Repeater {
                                model: win.remUp.slice(0, 3)
                                UiRow {
                                    required property var modelData
                                    width: parent.width; dense: true
                                    icon: "bell"; title: modelData.title; meta: modelData.left
                                }
                            }
                            UiEmpty {
                                visible: home.todays.length + home.later.length + win.remUp.length === 0
                                anchors.horizontalCenter: parent.horizontalCenter; topPadding: 12
                                icon: "check-check"; text: "A clear day"; hint: "Type above to add a task, or ask the assistant to plan your day."
                            }
                        }
                    }

                    // waiting on clients: jobs parked on "Waiting on them" for 3+ days
                    Column {
                        visible: home.waits.length > 0
                        width: parent.width; spacing: 10
                        UiSection { width: parent.width; title: "Waiting on clients"; count: String(home.waits.length) }
                        Column {
                            width: parent.width; spacing: 1
                            Repeater {
                                model: home.waits.slice(0, 5)
                                UiRow {
                                    id: wr
                                    required property var modelData
                                    width: parent.width; dense: true
                                    icon: "hourglass"; iconColor: wr.modelData.days >= 7 ? t.warning : t.ink3
                                    title: modelData.title
                                    meta: modelData.client + "  ·  " + modelData.days + " days"
                                    onClicked: clients.openJob(wr.modelData.cid, wr.modelData.jid)
                                    UiButton { text: "Follow-up"; icon: "copy"; size: "sm"; variant: "ghost"
                                               onClicked: { clients.followUp(wr.modelData.cid, wr.modelData.jid); home.reloadWaits() } }
                                }
                            }
                        }
                    }

                    // focus instrument: ring gauge with ticks, glows while a block is running
                    Rectangle {
                        id: fi
                        width: parent.width; height: 170; radius: t.r3
                        color: home.fs.running ? Qt.alpha(t.accent, .06) : Qt.alpha(t.ink, .025)
                        border.width: 1; border.color: home.fs.running ? Qt.alpha(t.accent, .30) : t.line
                        Behavior on color { ColorAnimation { duration: t.med } }
                        readonly property real remain: (home.fs.ends || 0) - home.now
                        readonly property real frac: home.fs.running ? Math.max(0, Math.min(1, 1 - remain / Math.max(1, (home.fs.minutes || 25) * 60000))) : 0
                        UiBrackets { tone: home.fs.running ? Qt.alpha(t.accent, .7) : Qt.alpha(t.ink, .18); inset: 6 }
                        UiGauge {
                            id: gauge
                            width: 140; height: 140
                            anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                            value: home.fs.running ? Math.max(0.004, fi.frac) : 0
                            live: !!home.fs.running
                            Column {
                                anchors.centerIn: parent; spacing: 0
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: home.fs.running ? home.mmss(fi.remain) : "25:00"
                                       color: home.fs.running ? t.ink : t.ink3; font.family: t.mono; font.pixelSize: 24; font.features: { "tnum": 1 } }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: home.fs.running ? "remaining" : "ready"
                                       color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                            }
                        }
                        Column {
                            anchors { left: gauge.right; leftMargin: 20; right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                            spacing: 10
                            Row {
                                spacing: 8
                                Item {
                                    width: 10; height: 10; anchors.verticalCenter: parent.verticalCenter; visible: !!home.fs.running
                                    Rectangle { anchors.centerIn: parent; width: 18; height: 18; radius: 9; color: Qt.alpha(t.accent, .22) }
                                    Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: t.accent }
                                }
                                Text { text: home.fs.running ? (home.fs.label || "Focus") : "Focus"; color: home.fs.running ? t.accent : t.ink
                                       font.pixelSize: t.fsTitle; font.weight: Font.DemiBold }
                            }
                            Text { width: parent.width; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall
                                   text: home.fs.running ? "Do not disturb · ends " + Qt.formatTime(new Date(home.fs.ends), "HH:mm")
                                                         : (home.fs.todayMin ? home.fs.todayMin + " min focused today · notifications pause during a block"
                                                                             : "Notifications pause until the block ends") }
                            Row {
                                spacing: 6
                                Repeater {
                                    model: home.fs.running ? [] : [25, 50, 90]
                                    UiButton { required property int modelData; text: modelData + " min"; variant: modelData === 25 ? "primary" : "secondary"
                                               onClicked: pomo.start(modelData, "Focus") }
                                }
                                UiButton { visible: !!home.fs.running; text: "+5 min"; icon: "plus"; onClicked: pomo.extend(5) }
                                UiButton { visible: !!home.fs.running; text: "Stop"; icon: "square"; variant: "ghost"; onClicked: pomo.stop() }
                            }
                        }
                    }

                    Column {
                        width: parent.width; spacing: 10
                        UiSection { width: parent.width; title: "Recent files" }
                        Column {
                            width: parent.width; spacing: 1
                            Repeater {
                                model: home.recent.slice(0, 5)
                                UiRow {
                                    required property var modelData
                                    width: parent.width; dense: true
                                    title: modelData.name; meta: modelData.dir
                                    lead: Image { anchors.centerIn: parent; width: 18; height: 18; sourceSize: Qt.size(36, 36); asynchronous: true
                                                  source: "image://icon/mime:" + parent.parent.modelData.path }
                                    UiIconButton { icon: "folder-open"; tip: "Show in folder"; box: 26; iconSize: 14
                                                   onClicked: { sys.reveal(parent.parent.parent.modelData.path); win.hideWin() } }
                                    onClicked: { sys.open(modelData.path); win.hideWin() }
                                }
                            }
                        }
                    }
                }

                // ── right: systems instrument column ──
                Column {
                    Layout.fillWidth: true; Layout.preferredWidth: 40; Layout.alignment: Qt.AlignTop
                    spacing: 28

                    Rectangle {
                        width: parent.width; height: sysCol.height + 36; radius: t.r3
                        color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
                        UiBrackets { inset: 6 }
                    Column {
                        id: sysCol
                        x: 18; y: 16; width: parent.width - 36; spacing: 14
                        UiSection { width: parent.width; title: "Systems"
                                    UiButton { text: "Details"; icon: "arrow-up-right"; variant: "ghost"; size: "sm"; onClicked: win.go("system") } }
                        Grid {
                            width: parent.width; columns: 2; columnSpacing: 24; rowSpacing: 20
                            readonly property real cw: (width - columnSpacing) / 2
                            UiReadout { width: parent.cw; label: "CPU"; value: String(win.stats.cpu ?? 0); unit: "%"
                                        sub: win.stats.temp ? win.stats.temp + "° package" : ""; pct: win.stats.cpu ?? 0
                                        tone: (win.stats.cpu ?? 0) > 85 ? t.danger : t.ink2 }
                            UiReadout { width: parent.cw; label: "Memory"; value: (win.stats.memUsed || "—").replace(/[A-Za-z]+$/, ""); unit: (win.stats.memUsed || "").replace(/^[\d.]+/, "")
                                        sub: win.stats.memTotal ? "of " + win.stats.memTotal : ""; pct: win.stats.mem ?? 0
                                        tone: (win.stats.mem ?? 0) > 85 ? t.danger : (win.stats.mem ?? 0) > 70 ? t.warning : t.ink2 }
                            UiReadout { width: parent.cw; label: win.stats.charging ? "Battery · charging" : "Battery"; value: String(win.stats.bat ?? "—"); unit: "%"
                                        sub: win.stats.batLeft || ""; pct: win.stats.bat ?? 0
                                        tone: (win.stats.bat ?? 100) < 20 && !win.stats.charging ? t.danger : t.success; visible: (win.stats.bat ?? -1) >= 0 }
                            UiReadout { width: parent.cw; label: "Disk " + (win.stats.disks && win.stats.disks[0] ? win.stats.disks[0].mount : "")
                                        value: win.stats.disks && win.stats.disks[0] ? String(win.stats.disks[0].pct) : "—"; unit: "%"
                                        sub: win.stats.disks && win.stats.disks[0] ? win.stats.disks[0].used + " of " + win.stats.disks[0].total : ""
                                        pct: win.stats.disks && win.stats.disks[0] ? win.stats.disks[0].pct : 0 }
                        }
                        Text { width: parent.width; elide: Text.ElideRight; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }
                               text: "↓ " + (win.stats.down || "0") + "   ↑ " + (win.stats.up || "0") + "   ·   up " + (win.stats.uptime || "") }
                    }
                    }

                    Column {
                        width: parent.width; spacing: 12
                        UiSection { width: parent.width; title: "Controls" }
                        Flow {
                            width: parent.width; spacing: 8
                            Repeater {
                                model: [["wifi", win.tog.wifi ? "wifi" : "wifi-off", win.tog.wifi ? (win.tog.ssid || "Wi-Fi") : "Wi-Fi", !!win.tog.wifi],
                                        ["bt", "bluetooth", "Bluetooth", !!win.tog.bt],
                                        ["dnd", win.tog.dnd ? "bell-off" : "bell", "Do not disturb", !!win.tog.dnd],
                                        ["night", "moon", "Night light", !!win.tog.night],
                                        ["caffeine", "coffee", "Stay awake", !!win.tog.caffeine]]
                                UiButton { required property var modelData; size: "sm"; icon: modelData[1]; text: modelData[2]; checked: modelData[3]
                                           onClicked: sys.toggleAsync(modelData[0]) }
                            }
                        }
                        UiSlider { width: parent.width; icon: win.audio.muted ? "volume-x" : "volume-2"; value: win.audio.vol; dim: win.audio.muted
                                   onMoved: (v) => sys.setVolumeAsync(v); onIconClicked: sys.toggleMuteAsync() }
                        UiSlider { visible: win.bright >= 0; width: parent.width; icon: "sun"; value: win.bright; onMoved: (v) => sys.setBrightnessAsync(v) }
                    }

                    // now playing
                    Rectangle {
                        visible: !!win.media.ok
                        width: parent.width; height: 72; radius: t.r3; color: Qt.alpha(t.ink, .03)
                        Rectangle {
                            id: art; width: 48; height: 48; radius: t.r2; color: t.raised; clip: true
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            UiIcon { anchors.centerIn: parent; name: "music"; color: t.ink4; visible: artImg.status !== Image.Ready }
                            Image { id: artImg; anchors.fill: parent; source: win.media.art || ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize: Qt.size(96, 96) }
                        }
                        Column {
                            anchors { left: art.right; leftMargin: 12; right: ctl.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            spacing: 2
                            Text { width: parent.width; text: win.media.title || ""; color: t.ink; elide: Text.ElideRight; font.pixelSize: t.fsBody; font.weight: Font.Medium }
                            Text { width: parent.width; text: (win.media.artist || "") + (win.media.app ? "  ·  " + win.media.app : ""); color: t.ink3; elide: Text.ElideRight; font.pixelSize: t.fsSmall }
                        }
                        Row {
                            id: ctl; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 2
                            UiIconButton { icon: "skip-back"; onClicked: sys.mediaAsync("Previous") }
                            UiIconButton { icon: win.media.status === "Playing" ? "pause" : "play"; active: true; onClicked: sys.mediaAsync("PlayPause") }
                            UiIconButton { icon: "skip-forward"; onClicked: sys.mediaAsync("Next") }
                        }
                    }

                    Column {
                        width: parent.width; spacing: 12
                        UiSection { width: parent.width; title: "Launch" }
                        Flow {
                            width: parent.width; spacing: 6
                            Repeater {
                                model: home.freq.slice(0, 8)
                                Rectangle {
                                    id: la
                                    required property var modelData
                                    width: 64; height: 70; radius: t.r3
                                    color: lh.hovered ? Qt.alpha(t.ink, .05) : "transparent"
                                    Behavior on color { ColorAnimation { duration: t.fast } }
                                    Image { anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 8 } width: 30; height: 30
                                            source: "image://icon/" + la.modelData.icon; sourceSize: Qt.size(60, 60); asynchronous: true }
                                    Text { anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 8; margins: 4 }
                                           horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: la.modelData.title
                                           color: lh.hovered ? t.ink2 : t.ink3; font.pixelSize: t.fsMicro }
                                    HoverHandler { id: lh; cursorShape: Qt.PointingHandCursor }
                                    MouseArea { anchors.fill: parent; onClicked: { search.run(JSON.stringify(la.modelData), false); win.hideWin() } }
                                    UiTooltip { target: la; text: la.modelData.title; shown: lh.hovered }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
