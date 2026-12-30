// Work › Sites (sites.py, `sites`): client-site status board — live dot, latency readout + sparkline, SSL days, WordPress
// version, check now, add / edit / remove. Checks run in the backend every 10 min; nothing polls from here.
import QtQuick
import QtQuick.Controls.Basic as C
import "WorkSync.js" as WS

Item {
    id: sv
    property bool active: false
    property string _raw: ""
    property real now: Date.now()
    property int nUp: 0
    property int nDown: 0
    property int nSlow: 0
    property bool anyChecking: false
    readonly property int count: lm.count
    // form
    property bool formOpen: false
    property string editId: ""
    property string err: ""

    function ago(ts) {
        if (!ts) return "never checked"
        const s = Math.max(0, now / 1000 - ts)
        return s < 60 ? "just now" : s < 3600 ? Math.floor(s / 60) + "m ago" : s < 86400 ? Math.floor(s / 3600) + "h ago" : Math.floor(s / 86400) + "d ago"
    }
    function reload() {
        const j = sites.list()
        if (j === _raw) return
        _raw = j
        const arr = JSON.parse(j)
        let u = 0, d = 0, sl = 0, ck = false
        for (const r of arr) { if (r.state === "up") u++; else if (r.state === "down") d++; else if (r.state === "slow") sl++; if (r.checking) ck = true }
        nUp = u; nDown = d; nSlow = sl; anyChecking = ck
        WS.sync(lm, arr, "id")
    }
    function openForm(r) {
        editId = r ? r.id : ""; err = ""
        fUrl.text = r ? r.url : ""; fName.text = r ? r.name : ""; fKw.text = r ? r.keyword : ""
        formOpen = true; fUrl.focusInput()
    }
    function closeForm() { formOpen = false; editId = ""; err = "" }
    function save() {
        const e = editId ? sites.update(editId, fUrl.text, fName.text, fKw.text) : sites.add(fUrl.text, fName.text, fKw.text)
        if (e) { err = e; return }
        win.say(editId ? "Saved · checking…" : "Added · checking…")
        closeForm()
    }

    onActiveChanged: if (active) { now = Date.now(); reload() }
    Component.onCompleted: reload()
    Connections { target: sites; function onChanged() { sv.reload() } }
    Timer { interval: 30000; repeat: true; running: sv.active; onTriggered: sv.now = Date.now() }

    ListModel { id: lm }

    Flickable {
        id: fl
        anchors.fill: parent
        contentHeight: col.height + 32
        clip: true; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}

        Column {
            id: col
            x: 36; width: fl.width - 72
            spacing: 14

            // ── add / edit form ──
            Rectangle {
                visible: sv.formOpen
                width: parent.width; height: fc.height + 32; radius: t.r3
                color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
                Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }
                Keys.onEscapePressed: sv.closeForm()
                Column {
                    id: fc
                    x: 16; y: 16; width: parent.width - 32; spacing: 10
                    Text { text: sv.editId ? "Edit site" : "Add a site"; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium }
                    Grid {
                        id: fg
                        width: parent.width; spacing: 8
                        columns: width >= 640 ? 3 : 1
                        readonly property real cw: columns === 3 ? (width - 2 * spacing) / 3 : width
                        UiInput { id: fUrl; width: fg.columns === 3 ? fg.cw * 1.3 : fg.cw; icon: "globe"; placeholder: "https://client-site.com"; onAccepted: sv.save() }
                        UiInput { id: fName; width: fg.columns === 3 ? fg.cw * 0.8 : fg.cw; placeholder: "Name (optional)"; onAccepted: sv.save() }
                        UiInput { id: fKw; width: fg.columns === 3 ? fg.cw * 0.9 : fg.cw; placeholder: "Page must contain… (optional)"; onAccepted: sv.save() }
                    }
                    Item {
                        width: parent.width; height: 32
                        Row {
                            visible: sv.err !== ""; spacing: 6
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            UiIcon { name: "circle-alert"; size: 14; color: t.danger; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: sv.err; color: t.danger; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Row {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 8
                            UiButton { text: "Cancel"; variant: "ghost"; onClicked: sv.closeForm() }
                            UiButton { text: sv.editId ? "Save" : "Add & check"; variant: "primary"; icon: "check"; onClicked: sv.save() }
                        }
                    }
                }
            }

            // ── summary ──
            Row {
                visible: lm.count > 0
                spacing: 8
                UiBadge { icon: "circle-check-big"; tone: "success"; text: sv.nUp + " up" }
                UiBadge { visible: sv.nSlow > 0; icon: "gauge"; tone: "warning"; text: sv.nSlow + " slow" }
                UiBadge { visible: sv.nDown > 0; icon: "circle-alert"; tone: "danger"; text: sv.nDown + " down" }
                Text { text: sv.anyChecking ? "checking…" : "checked every 10 min"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                       anchors.verticalCenter: parent.verticalCenter; leftPadding: 6 }
            }

            // ── board ──
            Column {
                width: parent.width; spacing: 2
                Repeater {
                    model: lm
                    WorkSiteRow { width: col.width; board: sv }
                }
            }

            UiEmpty {
                visible: lm.count === 0 && !sv.formOpen
                anchors.horizontalCenter: parent.horizontalCenter; topPadding: 40
                icon: "globe"; text: "No client sites yet"
                hint: "Add a site to watch its uptime, response time, SSL expiry and WordPress version. You can also type “site+ url” in the command bar."
                actionText: "Add site"
                onAction: sv.openForm(null)
            }
        }
    }
}
