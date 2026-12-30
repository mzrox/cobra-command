// TIME panel on the WORK tab: automatic time tracking (timetrack.py, context `tt`).
// today total + live activity · top projects/apps · 7-day columns · weekly report · rules & clients.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Panel {
    id: pnl
    property bool active: false          // true while the WORK tab is on screen: only poll/animate then
    property string mode: "main"         // main | rules
    property var st: ({enabled: true, status: "starting", cur: null, today: 0, todayDur: "0m", rows: [], week: [], weekDur: "0m",
                       focusToday: 0, focusWeek: 0, rules: [], projects: [], idleOk: true})
    property string _raw: ""
    property real now: Date.now()
    property bool lastWeek: false
    label: "TIME"; glyph: String.fromCodePoint(0xF0954)
    action: mode === "main" ? String.fromCodePoint(0xF0493) : "DONE"
    actionTip: mode === "main" ? "rules & clients" : ""
    onActionClicked: mode = mode === "main" ? "rules" : "main"

    function g(cp) { return String.fromCodePoint(cp) }
    function reload() {
        const j = tt.state()
        now = Date.now()
        if (j === _raw) return
        _raw = j
        st = JSON.parse(j)
        MS.fill(rowModel, st.rows)
        MS.sync(ruleModel, st.rules, "m")
    }
    function dur(ms) { const m = Math.max(0, Math.floor(ms / 60000)); return m >= 60 ? Math.floor(m / 60) + "h " + String(m % 60).padStart(2, "0") + "m" : m + "m" }
    function hm(min) { return min >= 60 ? Math.floor(min / 60) + "h " + (min % 60) + "m" : min + "m" }
    readonly property string statusText: st.status === "off" ? "tracking paused"
                                       : st.status === "locked" ? "screen locked — not counting"
                                       : st.status === "idle" ? "idle > 5 min — not counting"
                                       : st.status === "starting" ? "starting…"
                                       : st.status === "nokwin" ? "couldn't load the KWin tracking script"
                                       : "waiting for a window…"
    onActiveChanged: if (active) reload()
    Component.onCompleted: reload()
    Connections { target: tt; function onChanged() { if (pnl.active) pnl.reload() } }
    Timer { interval: 20000; repeat: true; running: pnl.active; onTriggered: pnl.reload() }

    ListModel { id: rowModel }
    ListModel { id: ruleModel }

    // ═════ main ═════
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 4
        spacing: 8
        visible: pnl.mode === "main"

        RowLayout {                                              // total + 7-day columns
            Layout.fillWidth: true
            spacing: 10
            Column {
                Layout.fillWidth: true
                spacing: 1
                Text { text: pnl.st.todayDur; color: c.ice; font.family: c.sans; font.pixelSize: 24; font.weight: Font.DemiBold }
                Text { width: parent.width; elide: Text.ElideRight; color: c.faint; font.family: c.mono; font.pixelSize: 10
                       text: "today  ·  this week " + pnl.st.weekDur }
            }
            Row {
                id: wk
                Layout.alignment: Qt.AlignBottom
                spacing: 4
                Repeater {
                    model: pnl.st.week
                    Item {
                        id: wc
                        required property var modelData
                        width: 18; height: 44
                        Rectangle {
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: dl.top; bottomMargin: 3 }
                            width: 10; radius: 3
                            height: Math.max(3, 28 * wc.modelData.frac)
                            color: wc.modelData.today ? c.cyan : Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], wcMa_hh.hovered ? 0.55 : 0.28)
                            Behavior on color { ColorAnimation { duration: 70 } }
                            Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        }
                        Text { id: dl; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                               text: wc.modelData.day; color: wc.modelData.today ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 9 }
                        HoverHandler { id: wcMa_hh }
                        MouseArea { id: wcMa; anchors.fill: parent; hoverEnabled: true }
                        ToolTip.visible: wcMa_hh.hovered; ToolTip.delay: 300; ToolTip.text: wc.modelData.date + "  ·  " + wc.modelData.dur
                    }
                }
            }
        }

        Rectangle {                                              // live activity
            Layout.fillWidth: true; Layout.preferredHeight: 30
            radius: 9; color: Qt.rgba(1, 1, 1, 0.025); border.width: 1; border.color: c.line
            Rectangle {
                id: dot
                anchors { left: parent.left; leftMargin: 11; verticalCenter: parent.verticalCenter }
                width: 7; height: 7; radius: 3.5
                color: pnl.st.cur ? c.green : pnl.st.status === "idle" || pnl.st.status === "locked" ? c.amber : c.faint
            }
            Text {
                anchors { left: dot.right; leftMargin: 9; right: since.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight; textFormat: Text.StyledText
                font.family: c.sans; font.pixelSize: 12
                color: pnl.st.cur ? c.ice : c.muted
                text: pnl.st.cur ? pnl.st.cur.name + (pnl.st.cur.kind === "p" && pnl.st.cur.app ? "<font color='" + c.muted + "'>  ·  " + pnl.st.cur.app + "</font>" : "")
                                 : pnl.statusText
            }
            Text {
                id: since
                anchors { right: parent.right; rightMargin: 11; verticalCenter: parent.verticalCenter }
                visible: !!pnl.st.cur
                text: pnl.st.cur ? pnl.dur(pnl.now - pnl.st.cur.since) : ""
                color: c.cyan; font.family: c.mono; font.pixelSize: 11
            }
        }

        Flickable {                                              // today's projects / apps
            id: rows
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; contentHeight: rowCol.height
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ThinBar {}
            Column {
              id: rowCol
              width: rows.width
              spacing: 2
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
                width: rows.width - 4; height: 32; radius: 8
                color: rwMa_hh.hovered ? c.raised : "transparent"
                Behavior on color { ColorAnimation { duration: 70 } }
                HoverHandler { id: rwMa_hh }
                MouseArea { id: rwMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                ToolTip.visible: rwMa_hh.hovered && rw.apps !== ""; ToolTip.delay: 600; ToolTip.text: rw.apps
                Text {
                    id: kg
                    anchors { left: parent.left; leftMargin: 8; top: parent.top; topMargin: 6 }
                    text: pnl.g(rw.kind === "p" ? 0xF024B : 0xF08C6)
                    color: rw.kind === "p" ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 12
                }
                Text {
                    anchors { left: kg.right; leftMargin: 7; right: cl.visible ? cl.left : rd.left; rightMargin: 8; verticalCenter: kg.verticalCenter }
                    text: rw.name; elide: Text.ElideRight
                    color: rw.kind === "p" ? c.ice : c.soft; font.family: c.sans; font.pixelSize: 12
                }
                Chip { id: cl; visible: rw.client !== ""; text: rw.client; tint: c.muted
                       anchors { right: rd.left; rightMargin: 8; verticalCenter: kg.verticalCenter } }
                Text { id: rd; anchors { right: parent.right; rightMargin: 8; verticalCenter: kg.verticalCenter }
                       text: rw.dur; color: c.soft; font.family: c.mono; font.pixelSize: 11 }
                Rectangle {
                    anchors { left: kg.right; leftMargin: 7; right: parent.right; rightMargin: 8; bottom: parent.bottom; bottomMargin: 4 }
                    height: 3; radius: 1.5; color: Qt.rgba(1, 1, 1, 0.05)
                    Rectangle {
                        height: 3; radius: 1.5; width: Math.max(3, parent.width * rw.frac)
                        color: rw.kind === "p" ? c.cyan : c.muted
                        opacity: rw.kind === "p" ? 0.85 : 0.6
                        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    }
                }
               }
              }
            }
            Empty { parent: rows; visible: rowModel.count === 0; text: pnl.st.enabled ? "nothing tracked yet today\nit fills in as you work" : "tracking is paused" }
        }

        RowLayout {                                              // report + privacy
            Layout.fillWidth: true
            spacing: 6
            Btn {
                text: pnl.st.enabled ? "on" : "paused"
                glyph: pnl.st.enabled ? "●" : pnl.g(0xF040A)
                active: pnl.st.enabled; fontSize: 11; implicitHeight: 28
                ToolTip.visible: hovered; ToolTip.delay: 400; ToolTip.text: pnl.st.enabled ? "pause time tracking" : "resume time tracking"
                onClicked: tt.setEnabled(!pnl.st.enabled)
            }
            Btn { text: "report"; glyph: pnl.g(0xF0219); fontSize: 11; implicitHeight: 28
                  ToolTip.visible: hovered; ToolTip.delay: 400; ToolTip.text: "weekly report → ~/Documents/COBRA Reports (md + csv), summary copied"
                  onClicked: { tt.weeklyReport(pnl.lastWeek ? -1 : 0); win.say("writing the report…") } }
            Btn { text: pnl.lastWeek ? "last wk" : "this wk"; fontSize: 11; implicitHeight: 28; active: pnl.lastWeek
                  onClicked: pnl.lastWeek = !pnl.lastWeek }
            Item { Layout.fillWidth: true }
            Text {
                text: pnl.g(0xF0E1B) + " " + pnl.hm(pnl.st.focusToday)
                color: pnl.st.focusToday > 0 ? c.soft : c.faint; font.family: c.mono; font.pixelSize: 10
                HoverHandler { id: fcMa_hh }
                MouseArea { id: fcMa; anchors.fill: parent; hoverEnabled: true }
                ToolTip.visible: fcMa_hh.hovered; ToolTip.delay: 300
                ToolTip.text: "focus timer: " + pnl.hm(pnl.st.focusToday) + " today · " + pnl.hm(pnl.st.focusWeek) + " this week"
            }
            Text {
                leftPadding: 6
                text: pnl.g(0xF0341)
                color: lcMa_hh.hovered ? c.soft : c.faint; font.family: c.mono; font.pixelSize: 10
                HoverHandler { id: lcMa_hh }
                MouseArea { id: lcMa; anchors.fill: parent; hoverEnabled: true }
                ToolTip.visible: lcMa_hh.hovered; ToolTip.delay: 300
                ToolTip.text: "all tracking stays on this machine (~/.local/share/hud-pim/timetrack) — nothing is sent anywhere"
            }
        }
    }

    // ═════ rules & clients ═════
    Flickable {
        anchors.fill: parent
        anchors.margins: 4
        visible: pnl.mode === "rules"
        clip: true; contentHeight: rc.height
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ThinBar {}
        Column {
            id: rc
            width: parent.width - 8
            spacing: 6
            Text { width: parent.width; elide: Text.ElideRight; text: "RULES  ·  title contains → project"; color: c.faint; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 1.5 }
            Repeater {
                model: ruleModel
                Rectangle {
                    id: rr
                    required property string m
                    required property string p
                    required property int i
                    width: rc.width; height: 30; radius: 8
                    color: rrMa_hh.hovered ? c.raised : Qt.rgba(1, 1, 1, 0.025)
                    Behavior on color { ColorAnimation { duration: 70 } }
                    HoverHandler { id: rrMa_hh }
                    MouseArea { id: rrMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    Text { anchors { left: parent.left; leftMargin: 10; right: rx.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                           elide: Text.ElideRight; textFormat: Text.StyledText; font.family: c.sans; font.pixelSize: 12; color: c.soft
                           text: "“" + rr.m + "”<font color='" + c.faint + "'>  →  </font><font color='" + c.ice + "'>" + rr.p + "</font>" }
                    Btn { id: rx; anchors { right: parent.right; rightMargin: 3; verticalCenter: parent.verticalCenter }
                          glyph: "✕"; fontSize: 9; implicitHeight: 24; implicitWidth: armed ? 52 : 24; danger: true; confirm: true
                          onClicked: tt.removeRule(rr.i) }
                }
            }
            Text { visible: ruleModel.count === 0; width: parent.width; wrapMode: Text.WordWrap
                   text: "no rules yet — VS Code folders, terminal paths and project names in titles are matched automatically"
                   color: c.faint; font.family: c.mono; font.pixelSize: 10; lineHeight: 1.3 }
            RowLayout {
                width: rc.width; spacing: 5
                Field { id: fm; Keys.onReturnPressed: rc.add(); Keys.onEnterPressed: rc.add(); Layout.fillWidth: true; Layout.preferredWidth: 10; placeholderText: "title contains" }
                Field { id: fp; Keys.onReturnPressed: rc.add(); Keys.onEnterPressed: rc.add(); Layout.fillWidth: true; Layout.preferredWidth: 10; placeholderText: "project" }
                Field { id: fc; Keys.onReturnPressed: rc.add(); Keys.onEnterPressed: rc.add(); Layout.fillWidth: true; Layout.preferredWidth: 8; placeholderText: "client" }
                Btn { glyph: "+"; implicitWidth: 30; implicitHeight: 30; active: fm.text !== "" && fp.text !== ""
                      onClicked: rc.add() }
            }
            function add() {
                if (fm.text.trim() === "" || fp.text.trim() === "") { win.say("rule needs “title contains” and a project"); return }
                tt.addRule(fm.text, fp.text, fc.text); fm.text = ""; fp.text = ""; fc.text = ""
            }
            Item { width: 1; height: 6 }
            Text { width: parent.width; elide: Text.ElideRight; text: "CLIENTS  ·  projects this week"; color: c.faint; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 1.5 }
            Repeater {
                model: pnl.mode === "rules" ? pnl.st.projects : []
                RowLayout {
                    id: cr
                    required property var modelData
                    width: rc.width; spacing: 6
                    Text { Layout.fillWidth: true; Layout.preferredWidth: 12; text: cr.modelData.name; elide: Text.ElideRight
                           color: c.soft; font.family: c.sans; font.pixelSize: 12 }
                    Text { text: cr.modelData.dur; color: c.faint; font.family: c.mono; font.pixelSize: 10 }
                    Field { Layout.fillWidth: true; Layout.preferredWidth: 10; implicitHeight: 28; text: cr.modelData.client; placeholderText: "client"
                            Keys.onReturnPressed: focus = false; Keys.onEnterPressed: focus = false
                            onEditingFinished: tt.setClient(cr.modelData.name, text) }
                }
            }
            Text { visible: pnl.st.projects.length === 0; text: "no projects tracked this week yet"; color: c.faint; font.family: c.mono; font.pixelSize: 10 }
            Item { width: 1; height: 6 }
            Text { width: rc.width; wrapMode: Text.WordWrap; lineHeight: 1.3
                   text: pnl.g(0xF0341) + "  private: the active window's app + title are matched on this machine; only project/app names and times are stored (~/.local/share/hud-pim/timetrack, 120 days). Pauses after 5 min idle or when the screen locks."
                   color: c.faint; font.family: c.mono; font.pixelSize: 10 }
        }
    }

    component Field: TextField {
        id: tf
        implicitHeight: 30
        leftPadding: 9; rightPadding: 9
        color: c.ice; font.family: c.sans; font.pixelSize: 12
        placeholderTextColor: c.faint
        selectionColor: c.cyan; selectedTextColor: "#03141a"
        background: Rectangle { radius: 8; color: c.base; border.width: 1
                                border.color: tf.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                                Behavior on border.color { ColorAnimation { duration: 140 } } }
    }
}
