// SITES panel on the WORK tab: uptime · response time · SSL days · WordPress version (backend: sites.py, ctx `sites`)
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Panel {
    id: pnl
    property bool active: false          // true while the WORK tab is on screen: only poll/animate then
    label: "SITES"; glyph: String.fromCodePoint(0xF059F)
    count: lm.count
    action: form.visible ? String.fromCodePoint(0xF0156) : "+"
    actionTip: form.visible ? "close" : "add a site"
    onActionClicked: form.visible ? form.close() : form.openFor(null)

    property string _raw: ""
    property real now: Date.now()
    property int nUp: 0
    property int nDown: 0
    property int nSlow: 0
    property bool anyChecking: false
    function g(cp) { return String.fromCodePoint(cp) }
    function ago(t) {
        if (!t) return "never"
        const s = Math.max(0, (now / 1000) - t)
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
        MS.sync(lm, arr, "id")
    }
    onActiveChanged: if (active) { now = Date.now(); reload() }
    Component.onCompleted: reload()
    Connections { target: sites; function onChanged() { pnl.reload() } }
    Timer { interval: 30000; repeat: true; running: pnl.active; onTriggered: pnl.now = Date.now() }

    component IBtn: Rectangle {
        id: ib
        property string glyph
        property string tip: ""
        property bool confirm: false
        property bool armed: false
        signal clicked()
        width: 24; height: 24; radius: 12
        color: armed ? Qt.rgba(1, 0.3, 0.43, 0.22) : ibMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.26)
             : ibMa_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.14) : "transparent"
        scale: ibMa.pressed ? 0.95 : 1
        Behavior on color { ColorAnimation { duration: 70 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Text { anchors.centerIn: parent; text: ib.glyph; font.family: c.mono; font.pixelSize: 13
               color: ib.armed ? c.red : ibMa_hh.hovered ? (ib.confirm ? c.red : c.cyan) : c.muted
               Behavior on color { ColorAnimation { duration: 70 } } }
        Timer { id: disarm; interval: 3000; onTriggered: ib.armed = false }
        HoverHandler { id: ibMa_hh }
        MouseArea { id: ibMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { if (ib.confirm && !ib.armed) { ib.armed = true; disarm.restart(); return } ib.armed = false; ib.clicked() } }
        ToolTip.visible: ibMa_hh.hovered; ToolTip.delay: 450; ToolTip.text: ib.armed ? "click again to remove" : ib.tip
    }
    component Field: TextField {
        id: tf
        height: 32
        leftPadding: 11; rightPadding: 11
        color: c.ice; font.family: c.sans; font.pixelSize: 13
        placeholderTextColor: c.faint
        selectionColor: c.cyan; selectedTextColor: "#03141a"
        background: Rectangle { radius: 9; color: c.base; border.width: 1
                                border.color: tf.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                                Behavior on border.color { ColorAnimation { duration: 140 } } }
        Keys.onReturnPressed: form.save()
        Keys.onEnterPressed: form.save()
        Keys.onEscapePressed: form.close()
        Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }      // the window-wide Esc (hide) must not steal it
    }

    ListModel { id: lm }

    // ── summary + check all ─────────────────────────────────────────────
    Item {
        id: top
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 30
        Row {
            anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
            width: Math.min(implicitWidth, top.width - 4 - (checkBtn.visible ? checkBtn.width + 8 : 0)); clip: true
            spacing: 10
            Text { text: "● " + pnl.nUp + " up"; color: c.green; font.family: c.mono; font.pixelSize: 11; visible: lm.count > 0 }
            Text { text: "● " + pnl.nSlow + " slow"; color: c.amber; font.family: c.mono; font.pixelSize: 11; visible: pnl.nSlow > 0 }
            Text { text: "● " + pnl.nDown + " down"; color: c.red; font.family: c.mono; font.pixelSize: 11; visible: pnl.nDown > 0 }
            Text { text: "every 10 min"; color: c.faint; font.family: c.mono; font.pixelSize: 10; visible: lm.count === 0 }
        }
        Btn {
            id: checkBtn
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            visible: lm.count > 0
            implicitHeight: 26; fontSize: 11
            text: top.width < 300 ? "" : pnl.anyChecking ? "checking…" : "check now"; glyph: pnl.g(0xF0450)
            onClicked: sites.checkNow("")
        }
    }

    // ── add / edit ──────────────────────────────────────────────────────
    Column {
        id: form
        anchors { left: parent.left; right: parent.right; top: top.bottom; topMargin: 8 }
        visible: false
        spacing: 6
        property string editId: ""
        property string err: ""
        function openFor(r) {
            editId = r ? r.id : ""; err = ""
            fUrl.text = r ? r.url : ""; fName.text = r ? r.name : ""; fKw.text = r ? r.keyword : ""
            visible = true; fUrl.forceActiveFocus()
        }
        function close() { visible = false; editId = ""; err = "" }
        function save() {
            const e = editId ? sites.update(editId, fUrl.text, fName.text, fKw.text) : sites.add(fUrl.text, fName.text, fKw.text)
            if (e) { err = e; return }
            win.say(editId ? "saved · checking…" : "added · checking…")
            close()
        }
        Text { text: form.editId ? "EDIT SITE" : "ADD SITE"; color: c.faint; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 1.5; leftPadding: 2 }
        Field { id: fUrl; width: parent.width; placeholderText: "https://client-site.com" }
        Field { id: fName; width: parent.width; placeholderText: "name (optional)" }
        Field { id: fKw; width: parent.width; placeholderText: "page must contain… (optional)" }
        Text { visible: form.err !== ""; text: form.err; color: c.red; font.family: c.mono; font.pixelSize: 11; leftPadding: 2 }
        Row {
            spacing: 6
            Btn { text: form.editId ? "save" : "add & check"; active: true; implicitHeight: 28; fontSize: 11; onClicked: form.save() }
            Btn { text: "cancel"; implicitHeight: 28; fontSize: 11; onClicked: form.close() }
        }
        Item { width: 1; height: 4 }
        Rectangle { width: parent.width; height: 1; color: c.line }
    }

    // ── list ────────────────────────────────────────────────────────────
    ListView {
        id: lv
        anchors { left: parent.left; right: parent.right; top: form.visible ? form.bottom : top.bottom; bottom: parent.bottom; topMargin: 8 }
        clip: true
        spacing: 6
        model: lm
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        ScrollBar.vertical: ThinBar {}

        delegate: Rectangle {
            id: row
            required property var model
            readonly property bool hot: rMa_hh.hovered
            readonly property color tone: model.state === "up" ? c.green : model.state === "slow" ? c.amber : model.state === "down" ? c.red : c.faint
            readonly property var hist: model.hist ? model.hist.split(",").map(Number) : []
            readonly property real histMax: Math.max(2000, ...hist)
            width: lv.width - 8
            height: 74
            radius: 11
            color: rMa.pressed ? Qt.rgba(1, 1, 1, 0.07) : hot ? c.raised : Qt.rgba(1, 1, 1, 0.018)
            border.width: 1
            border.color: model.state === "down" ? Qt.rgba(1, 0.3, 0.43, 0.35) : hot ? Qt.rgba(1, 1, 1, 0.10) : c.line
            scale: rMa.pressed ? 0.98 : 1
            Behavior on color { ColorAnimation { duration: 70 } }
            Behavior on border.color { ColorAnimation { duration: 70 } }
            Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
            HoverHandler { id: rMa_hh }
            MouseArea { id: rMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { sites.open(row.model.id); win.hideWin() } }
            ToolTip.visible: hot && !actsHover.hovered; ToolTip.delay: 900; ToolTip.text: row.model.url + (row.model.err ? "\n" + row.model.err : "")

            Rectangle {
                id: dot
                anchors { left: parent.left; leftMargin: 12; top: parent.top; topMargin: 15 }
                width: 9; height: 9; radius: 4.5; color: row.tone
                SequentialAnimation on opacity {
                    running: row.model.checking && pnl.active; loops: Animation.Infinite
                    onRunningChanged: if (!running) dot.opacity = 1
                    NumberAnimation { to: 0.25; duration: 450 } NumberAnimation { to: 1; duration: 450 }
                }
                Rectangle { anchors.centerIn: parent; width: 17; height: 17; radius: 8.5; color: "transparent"
                            border.width: 1; border.color: Qt.rgba(row.tone.r, row.tone.g, row.tone.b, 0.35); visible: row.model.state === "down" }
            }
            Text {
                id: ttl
                anchors { left: dot.right; leftMargin: 10; right: right1.left; rightMargin: 8; verticalCenter: dot.verticalCenter }
                text: row.model.title; elide: Text.ElideRight
                color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium
            }
            Item {
                id: right1
                anchors { right: parent.right; rightMargin: 10; verticalCenter: dot.verticalCenter }
                width: Math.max(msT.implicitWidth, acts.width); height: 24
                Text { id: msT; anchors { right: parent.right; verticalCenter: parent.verticalCenter } visible: !row.hot
                       text: row.model.ms >= 0 ? row.model.ms + " ms" : (row.model.state === "down" ? "down" : "—")
                       color: row.model.ms > 2000 ? c.amber : row.model.ms < 0 && row.model.state === "down" ? c.red : c.soft
                       font.family: c.mono; font.pixelSize: 11 }
                Row {
                    id: acts
                    HoverHandler { id: actsHover }
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    visible: row.hot
                    spacing: 0
                    IBtn { glyph: pnl.g(0xF0450); tip: "check now"; onClicked: sites.checkNow(row.model.id) }
                    IBtn { glyph: pnl.g(0xF03EB); tip: "edit"; onClicked: form.openFor({id: row.model.id, url: row.model.url, name: row.model.name, keyword: row.model.keyword}) }
                    IBtn { glyph: pnl.g(0xF0A7A); tip: "remove"; confirm: true; onClicked: sites.remove(row.model.id) }
                }
            }
            // line 2: host · checked ……… sparkline
            Text {
                anchors { left: ttl.left; right: spark.left; rightMargin: 8; top: ttl.bottom; topMargin: 3 }
                text: (row.model.name ? row.model.host + "  ·  " : "") + (row.model.checking ? "checking…" : pnl.ago(row.model.checked))
                elide: Text.ElideRight; color: c.faint; font.family: c.mono; font.pixelSize: 10
            }
            Row {
                id: spark
                anchors { right: parent.right; rightMargin: 12; top: ttl.bottom; topMargin: 2 }
                height: 14; spacing: 1.5
                Repeater {
                    model: 12
                    Item {
                        required property int index
                        readonly property int k: index - (12 - row.hist.length)
                        readonly property real v: k >= 0 ? row.hist[k] : -2
                        width: 3; height: 14
                        Rectangle {
                            anchors.bottom: parent.bottom; width: 3; radius: 1
                            height: v === -2 ? 2 : v < 0 ? 14 : Math.max(2, 14 * Math.min(1, v / row.histMax))
                            color: v === -2 ? Qt.rgba(1, 1, 1, 0.06) : v < 0 ? c.red : v > 2000 ? c.amber
                                 : Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.75)
                        }
                    }
                }
            }
            // line 3: chips
            Row {
                anchors { left: ttl.left; right: parent.right; rightMargin: 10; bottom: parent.bottom; bottomMargin: 9 }
                spacing: 5
                Chip {
                    visible: row.model.ssl !== -9999 || row.model.sslErr !== ""
                    height: 18
                    text: row.model.ssl !== -9999 ? pnl.g(0xF033E) + " " + row.model.ssl + "d" : pnl.g(0xF033F) + " " + (row.model.sslErr === "no https" ? "no https" : "ssl!")
                    tint: row.model.ssl === -9999 ? c.red : row.model.ssl < 14 ? c.amber : c.green
                }
                Chip {
                    visible: row.model.wp
                    height: 18
                    text: pnl.g(0xF05B4) + " " + (row.model.wpVer || "wp") + (row.model.outdated ? " → " + row.model.latest : "")
                    tint: row.model.outdated ? c.amber : "#7aa7ff"
                }
                Text {
                    visible: row.model.state === "down" && row.model.err !== ""
                    width: Math.max(40, parent.width - x)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.model.err; elide: Text.ElideRight
                    color: c.red; font.family: c.mono; font.pixelSize: 10
                }
            }
        }
    }
    Empty {
        visible: lm.count === 0 && !form.visible
        anchors.centerIn: lv
        text: "no client sites yet\nadd one with +  ·  or  site+ url"
    }
}
