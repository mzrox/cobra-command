// PROJECTS panel on the WORK tab: git projects · status · open / dev server / pull (backend: projects.py, ctx `proj`)
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Panel {
    id: pnl
    property bool active: false          // true while the WORK tab is on screen: only poll/animate then
    label: "PROJECTS"; glyph: String.fromCodePoint(0xF0645)
    count: lm.count
    action: String.fromCodePoint(0xF0450); actionTip: "refresh git status"
    onActionClicked: { proj.refresh(); win.say("refreshing projects…") }

    property var all: []
    property var meta: ({})
    property string _raw: ""
    property string openPath: ""
    property var det: ({status: [], log: [], dev: ""})
    function g(cp) { return String.fromCodePoint(cp) }

    function reload() {
        meta = JSON.parse(proj.meta())
        const j = proj.list()
        if (j === _raw) return
        _raw = j; all = JSON.parse(j); apply()
    }
    function apply() {
        const q = filt.text.trim().toLowerCase()
        const arr = q ? all.filter(r => r.name.toLowerCase().indexOf(q) >= 0 || r.short.toLowerCase().indexOf(q) >= 0
                                     || r.stack.indexOf(q) >= 0 || r.branch.toLowerCase().indexOf(q) >= 0) : all
        if (lvHover.hovered && !q) MS.patch(lm, arr, "path"); else MS.sync(lm, arr, "path")
    }
    function expand(p) {
        if (openPath === p) { openPath = ""; return }
        det = {status: [], log: [], dev: "", loading: true}
        openPath = p; proj.details(p)
    }

    onActiveChanged: if (active) reload()
    Component.onCompleted: reload()
    Connections {
        target: proj
        function onChanged() { pnl.reload(); if (pnl.openPath !== "" && pnl.active) proj.details(pnl.openPath) }
        function onDetailsReady(p, j) { if (p === pnl.openPath) pnl.det = JSON.parse(j) }
    }
    Timer { interval: 60000; repeat: true; running: pnl.active; triggeredOnStart: true; onTriggered: proj.refresh() }

    // small round icon button
    component IBtn: Rectangle {
        id: ib
        property string glyph
        property string tip: ""
        property color tint: c.soft
        property bool lit: false
        signal clicked()
        width: 26; height: 26; radius: 13
        color: ibMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.26)
             : ibMa_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.14)
             : lit ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.10) : "transparent"
        scale: ibMa.pressed ? 0.95 : 1
        Behavior on color { ColorAnimation { duration: 70 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Text { anchors.centerIn: parent; text: ib.glyph; font.family: c.mono; font.pixelSize: 14
               color: ibMa_hh.hovered ? c.cyan : ib.lit ? c.cyan : ib.tint
               Behavior on color { ColorAnimation { duration: 70 } } }
        HoverHandler { id: ibMa_hh }
        MouseArea { id: ibMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.clicked() }
        ToolTip.visible: tip !== "" && ibMa_hh.hovered; ToolTip.delay: 450; ToolTip.text: tip
    }

    ListModel { id: lm }

    TextField {
        id: filt
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 34
        leftPadding: 34; rightPadding: 12
        color: c.ice; font.family: c.sans; font.pixelSize: 13
        placeholderText: "filter projects…"; placeholderTextColor: c.faint
        selectionColor: c.cyan; selectedTextColor: "#03141a"
        background: Rectangle { radius: 10; color: c.base; border.width: 1
                                border.color: filt.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                                Behavior on border.color { ColorAnimation { duration: 140 } } }
        Text { anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
               text: pnl.g(0xF0349); color: filt.activeFocus ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 14 }
        onTextChanged: pnl.apply()
        Keys.onEscapePressed: (e) => { if (text !== "") { text = ""; e.accepted = true } else e.accepted = false }
        Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && text !== "") e.accepted = true }   // first Esc clears, the next hides
    }

    Text {
        id: hint
        anchors { left: parent.left; right: parent.right; top: filt.bottom; topMargin: 7; leftMargin: 4 }
        visible: pnl.meta.gh === false
        text: pnl.meta.ghMissing ? "install github-cli for PR / issue counts" : "gh auth login  for PRs & issues"
        color: c.faint; font.family: c.mono; font.pixelSize: 10
    }

    ListView {
        id: lv
        anchors { left: parent.left; right: parent.right; top: hint.visible ? hint.bottom : filt.bottom; bottom: foot.top; topMargin: 8; bottomMargin: foot.visible ? 6 : 0 }
        clip: true
        spacing: 6
        model: lm
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        reuseItems: false
        cacheBuffer: 400
        ScrollBar.vertical: ThinBar {}
        HoverHandler { id: lvHover }

        delegate: Rectangle {
            id: card
            required property var model
            readonly property bool open: pnl.openPath === model.path
            readonly property bool hot: cMa_hh.hovered
            width: lv.width - 10
            height: 86 + (open ? detCol.implicitHeight + 10 : 0)
            radius: 11
            color: hot || open ? c.raised : Qt.rgba(1, 1, 1, 0.018)
            border.width: 1
            border.color: model.dev ? Qt.rgba(0.2, 0.83, 0.6, 0.35) : open ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.3) : hot ? Qt.rgba(1, 1, 1, 0.10) : c.line
            clip: true
            Behavior on color { ColorAnimation { duration: 70 } }
            Behavior on border.color { ColorAnimation { duration: 70 } }
            Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            HoverHandler { id: cMa_hh }
            MouseArea { id: cMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton
                        onDoubleClicked: proj.openCode(card.model.path)
                        onClicked: pnl.expand(card.model.path) }

            // row 1: pin · name · stack · dev ………… rel
            Item {
                id: r1
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 10; rightMargin: 12; topMargin: 9 }
                height: 20
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 7
                    Text {
                        id: star
                        anchors.verticalCenter: parent.verticalCenter
                        text: pnl.g(card.model.pinned ? 0xF04CE : 0xF04D2)
                        color: card.model.pinned ? c.amber : stMa_hh.hovered ? c.soft : (card.hot ? c.faint : "transparent")
                        font.family: c.mono; font.pixelSize: 14
                        scale: stMa.pressed ? 0.85 : 1
                        Behavior on color { ColorAnimation { duration: 70 } }
                        HoverHandler { id: stMa_hh }
                        MouseArea { id: stMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: proj.togglePin(card.model.path) }
                        ToolTip.visible: stMa_hh.hovered; ToolTip.delay: 500; ToolTip.text: card.model.pinned ? "unpin" : "pin to top"
                    }
                    Text {
                        id: nm
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, r1.width - star.width - rel.implicitWidth - (stk.visible ? stk.width : 0) - (devB.visible ? devB.width : 0) - 44)
                        text: card.model.name; elide: Text.ElideRight
                        color: c.ice; font.family: c.sans; font.pixelSize: 14; font.weight: Font.DemiBold
                    }
                    Chip {
                        id: stk
                        anchors.verticalCenter: parent.verticalCenter
                        visible: card.model.stack !== ""
                        height: 17; text: card.model.stack
                        tint: card.model.stack.indexOf("wp") === 0 || card.model.stack === "wordpress" ? "#7aa7ff" : c.cyan
                    }
                    Rectangle {
                        id: devB
                        anchors.verticalCenter: parent.verticalCenter
                        visible: card.model.dev; width: dvT.implicitWidth + 16; height: 17; radius: 8.5
                        color: Qt.rgba(0.2, 0.83, 0.6, 0.13)
                        Text { id: dvT; anchors.centerIn: parent; text: "● :" + card.model.port; color: c.green; font.family: c.mono; font.pixelSize: 10 }
                    }
                }
                Text {
                    id: rel
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: card.model.rel; color: c.faint; font.family: c.mono; font.pixelSize: 10
                }
            }
            // row 2: last commit
            Text {
                id: r2
                anchors { left: parent.left; right: parent.right; top: r1.bottom; leftMargin: 17 + star.width; rightMargin: 12; topMargin: 2 }
                text: card.model.msg || (card.model.git ? "no commits yet" : card.model.short)
                elide: Text.ElideRight; color: c.muted; font.family: c.sans; font.pixelSize: 12
            }
            // row 3: git stats ………… actions
            Row {
                id: stats
                anchors { left: parent.left; leftMargin: 17 + star.width; verticalCenter: acts.verticalCenter }
                spacing: 10
                Text { visible: card.model.branch !== ""; text: pnl.g(0xF062C) + " " + card.model.branch; color: c.soft; font.family: c.mono; font.pixelSize: 11
                       width: Math.min(implicitWidth, 120); elide: Text.ElideRight }
                Text { visible: card.model.dirty > 0; text: "●" + card.model.dirty; color: c.amber; font.family: c.mono; font.pixelSize: 11
                       ToolTip.visible: dMa_hh.hovered; ToolTip.delay: 400; ToolTip.text: card.model.dirty + " uncommitted file(s)"
                       HoverHandler { id: dMa_hh }
                       MouseArea { id: dMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton } }
                Text { visible: card.model.ahead > 0 || card.model.behind > 0
                       text: (card.model.ahead > 0 ? "↑" + card.model.ahead : "") + (card.model.ahead > 0 && card.model.behind > 0 ? " " : "") + (card.model.behind > 0 ? "↓" + card.model.behind : "")
                       color: card.model.behind > 0 ? c.cyan : c.soft; font.family: c.mono; font.pixelSize: 11 }
                Text { visible: card.model.prs > 0; text: pnl.g(0xF0411) + card.model.prs; color: c.green; font.family: c.mono; font.pixelSize: 11
                       ToolTip.visible: pMa_hh.hovered; ToolTip.delay: 400; ToolTip.text: card.model.prs + " open pull request(s)"
                       HoverHandler { id: pMa_hh }
                       MouseArea { id: pMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton } }
                Text { visible: card.model.issues > 0; text: pnl.g(0xF0028) + card.model.issues; color: c.muted; font.family: c.mono; font.pixelSize: 11
                       ToolTip.visible: iMa_hh.hovered; ToolTip.delay: 400; ToolTip.text: card.model.issues + " open issue(s)"
                       HoverHandler { id: iMa_hh }
                       MouseArea { id: iMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton } }
            }
            Row {
                id: acts
                anchors { right: parent.right; rightMargin: 6; top: r2.bottom; topMargin: 4 }
                spacing: 1
                IBtn { glyph: pnl.g(0xF0A1E); tip: "open in VS Code"; onClicked: { proj.openCode(card.model.path); win.hideWin() } }
                IBtn { glyph: pnl.g(0xF018D); tip: "terminal here"; onClicked: { proj.terminal(card.model.path); win.hideWin() } }
                IBtn { glyph: pnl.g(0xF024B); tip: "open folder"; onClicked: { proj.folder(card.model.path); win.hideWin() } }
                IBtn { visible: card.model.remote !== ""; glyph: pnl.g(card.model.github !== "" ? 0xF02A4 : 0xF059F)
                       tip: card.model.github !== "" ? "open on GitHub" : "open remote"; onClicked: { proj.github(card.model.path); win.hideWin() } }
                IBtn { visible: card.model.script !== ""; glyph: pnl.g(card.model.dev ? 0xF04DB : 0xF040A); lit: card.model.dev
                       tint: card.model.dev ? c.green : c.soft
                       tip: card.model.dev ? "stop dev server" : "start dev server  (" + card.model.pm + " run " + card.model.script + ")"
                       onClicked: proj.devToggle(card.model.path) }
                IBtn { visible: card.model.script !== ""; glyph: pnl.g(0xF03CC); tip: "open localhost:" + card.model.port
                       onClicked: { proj.openLocal(card.model.path); win.hideWin() } }
                IBtn { visible: card.model.upstream; glyph: pnl.g(0xF01DA); tip: "git pull --ff-only"; onClicked: proj.pull(card.model.path) }
                IBtn { glyph: pnl.g(card.open ? 0xF0143 : 0xF0140); tip: card.open ? "" : "status & commits"; lit: card.open; onClicked: pnl.expand(card.model.path) }
            }

            // details
            Column {
                id: detCol
                visible: card.open
                anchors { left: parent.left; right: parent.right; top: acts.bottom; leftMargin: 14; rightMargin: 14; topMargin: 8 }
                spacing: 5
                Rectangle { width: parent.width; height: 1; color: c.line }
                Text { text: card.model.short; color: c.faint; font.family: c.mono; font.pixelSize: 10; width: parent.width; elide: Text.ElideMiddle }
                Text { visible: card.open && !!pnl.det.loading; text: "loading…"; color: c.faint; font.family: c.mono; font.pixelSize: 11 }
                Text { visible: card.open && !pnl.det.loading && card.model.git; text: (pnl.det.status || []).length ? "CHANGES" : "working tree clean"
                       color: (pnl.det.status || []).length ? c.faint : c.green; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 1.5 }
                Repeater {
                    model: card.open ? (pnl.det.status || []).slice(0, 12) : []
                    Text {
                        required property string modelData
                        width: detCol.width; elide: Text.ElideRight
                        text: modelData
                        color: modelData.indexOf("??") === 0 ? c.muted : modelData.trim().indexOf("D") === 0 ? c.red : c.amber
                        font.family: c.mono; font.pixelSize: 11
                    }
                }
                Text { visible: card.open && (pnl.det.status || []).length > 12; text: "+ " + ((pnl.det.status || []).length - 12) + " more"
                       color: c.faint; font.family: c.mono; font.pixelSize: 10 }
                Text { visible: card.open && (pnl.det.log || []).length > 0; text: "RECENT COMMITS"; topPadding: 4
                       color: c.faint; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 1.5 }
                Repeater {
                    model: card.open ? (pnl.det.log || []) : []
                    Row {
                        required property var modelData
                        width: detCol.width; spacing: 8
                        Text { text: modelData.h; color: c.cyan; font.family: c.mono; font.pixelSize: 11 }
                        Text { width: parent.width - 150; text: modelData.msg; elide: Text.ElideRight; color: c.soft; font.family: c.sans; font.pixelSize: 11 }
                        Text { text: modelData.rel.replace(" ago", ""); color: c.faint; font.family: c.mono; font.pixelSize: 10 }
                    }
                }
                Text { visible: card.open && (pnl.det.dev || "") !== ""; text: "DEV SERVER LOG"; topPadding: 4
                       color: c.faint; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 1.5 }
                Text { visible: card.open && (pnl.det.dev || "") !== ""; width: detCol.width; text: pnl.det.dev || ""; wrapMode: Text.NoWrap; elide: Text.ElideRight
                       color: c.muted; font.family: c.mono; font.pixelSize: 10; maximumLineCount: 8 }
                Row {
                    spacing: 6; topPadding: 4
                    Btn { visible: (pnl.det.dev || "") !== ""; text: "full log"; glyph: pnl.g(0xF0219); fontSize: 11; implicitHeight: 26; onClicked: proj.devLog(card.model.path) }
                    Btn { text: card.model.pinned ? "unpin" : "pin"; glyph: pnl.g(0xF0403); fontSize: 11; implicitHeight: 26; onClicked: proj.togglePin(card.model.path) }
                    Btn { text: "hide from list"; glyph: pnl.g(0xF0209); fontSize: 11; implicitHeight: 26; danger: true; confirm: true
                          onClicked: { pnl.openPath = ""; proj.hide(card.model.path) } }
                }
            }
        }
    }
    Empty {
        visible: lm.count === 0
        anchors.centerIn: lv
        text: filt.text.trim() !== "" ? "no project matches “" + filt.text.trim() + "”"
             : (pnl.meta.total || 0) === 0 ? "looking for git projects…\n~/Projects · ~/Documents · ~/dev · ~/code" : "every project is hidden"
    }
    Item {
        id: foot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: (pnl.meta.hidden || 0) > 0
        height: visible ? 26 : 0
        Text { anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
               text: pnl.meta.hidden + " hidden"; color: c.faint; font.family: c.mono; font.pixelSize: 10 }
        Btn { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
              text: "show all again"; fontSize: 10; implicitHeight: 24; onClicked: proj.unhideAll() }
    }
}
