// Work › Time: automatic time tracking (timetrack.py, `tt`). Instrument strip (today · live activity · week columns),
// today's top projects/apps as bars, title rules and clients. All data stays on this machine.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "WorkSync.js" as WS

Item {
    id: tv
    property bool active: false
    property var st: ({enabled: true, status: "starting", cur: null, today: 0, todayDur: "0m", rows: [], week: [], weekDur: "0m",
                       focusToday: 0, focusWeek: 0, rules: [], projects: [], idleOk: true})
    readonly property bool tracking: !!st.enabled
    property string _raw: ""
    property real now: Date.now()

    function reload() {
        const j = tt.state()
        now = Date.now()
        if (j === _raw) return
        _raw = j
        st = JSON.parse(j)
        WS.fill(rowModel, st.rows)
        WS.sync(ruleModel, st.rules, "m")
    }
    function hm(min) { return min >= 60 ? Math.floor(min / 60) + "h " + String(min % 60).padStart(2, "0") + "m" : min + "m" }
    function clock(ms) {
        const s = Math.max(0, Math.floor(ms / 1000)), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, x = s % 60
        return (h > 0 ? h + ":" + String(m).padStart(2, "0") : String(m)) + ":" + String(x).padStart(2, "0")
    }
    readonly property bool live: !!st.cur && st.status === "on"
    readonly property string statusText: st.status === "off" ? "Tracking is paused"
                                       : st.status === "locked" ? "Screen locked — not counting"
                                       : st.status === "idle" ? "Idle for 5 min — not counting"
                                       : st.status === "starting" ? "Starting…"
                                       : st.status === "nokwin" ? "Couldn't load the KWin tracking script"
                                       : "Waiting for a window…"

    onActiveChanged: if (active) reload()
    Component.onCompleted: reload()
    Connections { target: tt; function onChanged() { if (tv.active) tv.reload() } }
    Timer { interval: 20000; repeat: true; running: tv.active; onTriggered: tv.reload() }
    Timer { interval: 1000; repeat: true; running: tv.active && tv.live; onTriggered: tv.now = Date.now() }

    ListModel { id: rowModel }
    ListModel { id: ruleModel }

    Flickable {
        id: fl
        anchors.fill: parent
        contentHeight: body.height + 32
        clip: true; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}

        Column {
            id: body
            x: 36; width: fl.width - 72
            spacing: 28

            // ══ instrument strip ══
            Rectangle {
                id: strip
                width: parent.width; height: 150; radius: t.r3
                color: tv.live ? Qt.alpha(t.accent, .045) : Qt.alpha(t.ink, .025)
                border.width: 1; border.color: tv.live ? Qt.alpha(t.accent, .26) : t.line
                Behavior on color { ColorAnimation { duration: t.med } }
                UiBrackets { inset: 6; tone: tv.live ? Qt.alpha(t.accent, .6) : Qt.alpha(t.ink, .18) }
                readonly property bool narrow: width < 700

                RowLayout {
                    anchors { fill: parent; leftMargin: 22; rightMargin: 22; topMargin: 18; bottomMargin: 18 }
                    spacing: 22

                    // today readout
                    Column {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: strip.narrow ? 172 : 196
                        spacing: 6
                        Text { text: "Today"; color: t.ink3; font.pixelSize: t.fsSmall }
                        Text { id: big; text: tv.st.todayDur; color: t.ink; font.family: t.mono; font.pixelSize: strip.narrow ? 32 : 40; font.weight: Font.Light
                               font.features: { "tnum": 1 } }
                        Rectangle { width: Math.max(big.implicitWidth, 80); height: 1; color: t.line }
                        Text { text: "Week " + tv.st.weekDur + "  ·  focus " + tv.hm(tv.st.focusToday); color: t.ink3; font.family: t.mono
                               font.pixelSize: t.fsMicro; font.features: { "tnum": 1 }; width: parent.width; elide: Text.ElideRight
                               HoverHandler { id: fh }
                               UiTooltip { target: parent; shown: fh.hovered; text: "Focus timer: " + tv.hm(tv.st.focusToday) + " today · " + tv.hm(tv.st.focusWeek) + " this week" } }
                    }
                    Rectangle { Layout.fillHeight: true; width: 1; color: t.line }

                    // live activity
                    Column {
                        Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                        spacing: 8
                        Row {
                            spacing: 8
                            WorkGlowDot { anchors.verticalCenter: parent.verticalCenter; glow: tv.live
                                          tone: tv.live ? t.accent : tv.st.status === "idle" || tv.st.status === "locked" ? t.warning : t.ink4 }
                            Text { text: tv.live ? "Tracking now" : "Not tracking"; color: tv.live ? t.accent : t.ink3; font.pixelSize: t.fsSmall
                                   anchors.verticalCenter: parent.verticalCenter }
                        }
                        Text { width: parent.width; elide: Text.ElideRight; color: tv.st.cur ? t.ink : t.ink2
                               font.pixelSize: t.fsTitle; font.weight: Font.DemiBold
                               text: tv.st.cur ? tv.st.cur.name : tv.statusText }
                        Row {
                            spacing: 8; visible: !!tv.st.cur
                            Text { text: tv.st.cur ? tv.clock(tv.now - tv.st.cur.since) : ""; color: tv.live ? t.ink2 : t.ink3; font.family: t.mono
                                   font.pixelSize: t.fsBody; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                            Text { visible: !!tv.st.cur && tv.st.cur.kind === "p" && !!tv.st.cur.app; text: tv.st.cur ? "in " + tv.st.cur.app : ""
                                   color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                            UiBadge { visible: !!tv.st.cur && !!tv.st.cur.client; text: tv.st.cur ? tv.st.cur.client || "" : ""; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                    Rectangle { Layout.fillHeight: true; width: 1; color: t.line }

                    // week: 7 segmented columns
                    Column {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8
                        Text { text: "Last 7 days"; color: t.ink3; font.pixelSize: t.fsSmall }
                        Row {
                            spacing: strip.narrow ? 6 : 9
                            Repeater {
                                model: tv.st.week
                                Item {
                                    id: wc
                                    required property var modelData
                                    width: 18; height: 84
                                    readonly property int cells: 10
                                    readonly property int on: modelData.sec > 0 ? Math.max(1, Math.round(modelData.frac * cells)) : 0
                                    Column {
                                        anchors { horizontalCenter: parent.horizontalCenter; bottom: dl.top; bottomMargin: 6 }
                                        spacing: 2
                                        Repeater {
                                            model: wc.cells
                                            Rectangle {
                                                required property int index
                                                readonly property bool lit: wc.cells - 1 - index < wc.on
                                                width: 14; height: 4; radius: 1
                                                color: !lit ? Qt.alpha(t.ink, wch.hovered ? .12 : .07)
                                                     : wc.modelData.today ? (wc.cells - 1 - index === wc.on - 1 ? t.accentHi : t.accent)
                                                     : Qt.alpha(t.ink2, wch.hovered ? .95 : .6)
                                            }
                                        }
                                    }
                                    Text { id: dl; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                                           text: wc.modelData.day; color: wc.modelData.today ? t.accent : t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                                    HoverHandler { id: wch }
                                    UiTooltip { target: wc; shown: wch.hovered; text: Qt.formatDate(new Date(wc.modelData.date + "T12:00:00"), "ddd d MMM") + "  ·  " + wc.modelData.dur }
                                }
                            }
                        }
                    }
                }
            }

            // ══ top today + rules/clients ══
            GridLayout {
                width: parent.width
                columns: width >= 760 ? 2 : 1
                columnSpacing: 36; rowSpacing: 28

                // top projects & apps
                Column {
                    Layout.fillWidth: true; Layout.preferredWidth: 56; Layout.alignment: Qt.AlignTop
                    spacing: 10
                    UiSection { width: parent.width; title: "Top today"; count: rowModel.count ? String(rowModel.count) : "" }
                    Column {
                        width: parent.width; spacing: 2
                        Repeater {
                            model: rowModel
                            Rectangle {
                                id: rw
                                required property string name
                                required property string kind
                                required property string dur
                                required property real frac
                                required property string client
                                required property string apps
                                width: parent.width; height: 44; radius: t.r2
                                color: rh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                                Behavior on color { ColorAnimation { duration: t.fast } }
                                HoverHandler { id: rh }
                                UiTooltip { target: rw; shown: rh.hovered && rw.apps !== ""; text: rw.apps }
                                UiIcon { id: ki; anchors { left: parent.left; leftMargin: 10; top: parent.top; topMargin: 8 }
                                         name: rw.kind === "p" ? "folder-git-2" : "app-window"; size: 15; color: rw.kind === "p" ? t.ink2 : t.ink3 }
                                Text { anchors { left: ki.right; leftMargin: 10; right: cl.visible ? cl.left : du.left; rightMargin: 8; verticalCenter: ki.verticalCenter }
                                       text: rw.name; elide: Text.ElideRight; color: rw.kind === "p" ? t.ink : t.ink2; font.pixelSize: t.fsBody
                                       font.weight: rw.kind === "p" ? Font.Medium : Font.Normal }
                                UiBadge { id: cl; visible: rw.client !== ""; text: rw.client; anchors { right: du.left; rightMargin: 10; verticalCenter: ki.verticalCenter } }
                                Text { id: du; anchors { right: parent.right; rightMargin: 10; verticalCenter: ki.verticalCenter }
                                       text: rw.dur; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                                // bar: hairline track + fill (projects brighter than apps)
                                Rectangle {
                                    anchors { left: ki.right; leftMargin: 10; right: parent.right; rightMargin: 10; bottom: parent.bottom; bottomMargin: 7 }
                                    height: 3; radius: 1.5; color: Qt.alpha(t.ink, .06)
                                    Rectangle {
                                        height: parent.height; radius: 1.5; width: Math.max(3, parent.width * rw.frac)
                                        color: rw.kind === "p" ? Qt.alpha(t.ink2, .85) : Qt.alpha(t.ink3, .55)
                                        Behavior on width { enabled: tv.active && !cfg.reduceMotion; NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
                                    }
                                }
                            }
                        }
                    }
                    UiEmpty {
                        visible: rowModel.count === 0
                        anchors.horizontalCenter: parent.horizontalCenter; topPadding: 16
                        icon: tv.tracking ? "timer" : "pause"
                        text: tv.tracking ? "Nothing tracked yet today" : "Time tracking is paused"
                        hint: tv.tracking ? "It fills in on its own as you work — projects are matched from VS Code, terminal and window titles."
                                         : "Turn tracking on to count time per project and app."
                        actionText: tv.tracking ? "" : "Resume tracking"
                        onAction: tt.setEnabled(true)
                    }
                }

                // rules & clients
                Column {
                    Layout.fillWidth: true; Layout.preferredWidth: 44; Layout.alignment: Qt.AlignTop
                    spacing: 10
                    UiSection { width: parent.width; title: "Rules"; subtitle: "window title → project" }
                    Column {
                        width: parent.width; spacing: 2
                        Repeater {
                            model: ruleModel
                            UiRow {
                                id: rr
                                required property string m
                                required property string p
                                required property int i
                                width: parent.width; dense: true; icon: "tag"
                                title: "“" + rr.m + "”  →  " + rr.p
                                WorkConfirmIcon { box: 26; iconSize: 14; label: "Remove rule"; onConfirmed: tt.removeRule(rr.i) }
                            }
                        }
                        Text { visible: ruleModel.count === 0; width: parent.width; wrapMode: Text.Wrap; leftPadding: 2; bottomPadding: 4
                               text: "No rules yet. VS Code folders, terminal paths and project names in titles are matched automatically."
                               color: t.ink3; font.pixelSize: t.fsSmall; lineHeight: 1.3 }
                    }
                    Grid {
                        id: addRule
                        width: parent.width; columns: 2; spacing: 6
                        readonly property real cw: (width - spacing) / 2
                        function add() {
                            if (fm.text.trim() === "" || fp.text.trim() === "") { win.say("!A rule needs “title contains” and a project"); return }
                            tt.addRule(fm.text, fp.text, fc.text); fm.text = ""; fp.text = ""; fc.text = ""; fm.focusInput()
                        }
                        UiInput { id: fm; width: addRule.cw; h: 32; placeholder: "Title contains"; onAccepted: addRule.add() }
                        UiInput { id: fp; width: addRule.cw; h: 32; placeholder: "Project"; onAccepted: addRule.add() }
                        UiInput { id: fc; width: addRule.cw; h: 32; placeholder: "Client (optional)"; onAccepted: addRule.add() }
                        UiButton { width: addRule.cw; text: "Add rule"; icon: "plus"; enabled: fm.text.trim() !== "" && fp.text.trim() !== ""; onClicked: addRule.add() }
                    }

                    Item { width: 1; height: 14 }
                    UiSection { width: parent.width; title: "Clients"; subtitle: "projects this week" }
                    Column {
                        width: parent.width; spacing: 4
                        Repeater {
                            model: tv.st.projects
                            Item {
                                id: cr
                                required property var modelData
                                width: parent.width; height: 34
                                Text { anchors { left: parent.left; leftMargin: 2; right: cd.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                       text: cr.modelData.name; elide: Text.ElideRight; color: t.ink2; font.pixelSize: t.fsBody }
                                Text { id: cd; anchors { right: ci.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                       text: cr.modelData.dur; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 } }
                                UiInput {
                                    id: ci; width: Math.min(170, parent.width * 0.46); h: 30; clearable: false
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    placeholder: "Client"; text: cr.modelData.client
                                    onAccepted: input.focus = false
                                    Connections { target: ci.input; function onEditingFinished() { tt.setClient(cr.modelData.name, ci.text) } }
                                }
                            }
                        }
                        Text { visible: tv.st.projects.length === 0; text: "No projects tracked this week yet"; color: t.ink3; font.pixelSize: t.fsSmall; leftPadding: 2 }
                    }

                    Item { width: 1; height: 10 }
                    Row {
                        width: parent.width; spacing: 8
                        UiIcon { name: "lock"; size: 13; color: t.ink3 }
                        Text { width: parent.width - 21; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall; lineHeight: 1.3
                               text: "Private: the active window's app and title are matched on this machine; only project/app names and times are kept (120 days). Pauses after 5 min idle or when the screen locks." }
                    }
                }
            }
        }
    }
}
