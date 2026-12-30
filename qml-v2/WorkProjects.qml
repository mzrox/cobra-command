// Work › Projects: dense list of git projects (left) + detail instrument for the selected one (right).
// Backend: projects.py (`proj`). Git status refreshes when shown and every 60 s while visible; details load per selection.
import QtQuick
import QtQuick.Controls.Basic as C
import "WorkSync.js" as WS

Item {
    id: pv
    property bool active: false
    property bool busy: false
    property var all: []
    property var meta: ({})
    property string _raw: ""
    property string selPath: ""
    property var det: ({status: [], log: [], dev: "", loading: true})
    readonly property var cur: { for (const r of all) if (r.path === selPath) return r; return null }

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
        if (lvHover.hovered && !q) WS.patch(lm, arr, "path"); else WS.sync(lm, arr, "path")
        if (lm.count && indexOf(selPath) < 0) select(lm.get(0).path)
    }
    function indexOf(p) { for (let i = 0; i < lm.count; i++) if (lm.get(i).path === p) return i; return -1 }
    function select(p) {
        if (p === selPath) return
        selPath = p
        det = {status: [], log: [], dev: "", loading: true}
        if (p) proj.details(p)
        const i = indexOf(p); if (i >= 0) lv.positionViewAtIndex(i, ListView.Contain)
    }
    function move(d) {
        if (!lm.count) return
        const i = indexOf(selPath)
        select(lm.get(Math.max(0, Math.min(lm.count - 1, (i < 0 ? 0 : i + d)))).path)
    }
    function refresh() { busy = true; proj.refresh() }
    function focusFilter() { filt.focusInput() }
    function code(p) { proj.openCode(p); win.hideWin() }

    onActiveChanged: if (active) { reload(); if (selPath) proj.details(selPath) }
    Component.onCompleted: reload()
    Connections {
        target: proj
        function onChanged() { pv.busy = false; pv.reload(); if (pv.selPath !== "" && pv.active) proj.details(pv.selPath) }
        function onDetailsReady(p, j) { if (p === pv.selPath) pv.det = JSON.parse(j) }
    }
    Timer { interval: 60000; repeat: true; running: pv.active; triggeredOnStart: true; onTriggered: pv.refresh() }

    ListModel { id: lm }

    readonly property real detW: Math.max(300, Math.min(400, (width - 72) * 0.42))

    // ═════ list ═════
    Item {
        id: left
        x: 36; width: pv.width - 72 - pv.detW - 24; height: parent.height

        UiInput {
            id: filt
            width: parent.width; icon: "search"; placeholder: "Filter by name, stack or branch"
            onTextChanged: pv.apply()
            Keys.onUpPressed: pv.move(-1)
            Keys.onDownPressed: pv.move(1)
            onAccepted: if (pv.selPath) pv.code(pv.selPath)
            Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && text !== "") e.accepted = true }
            Keys.onEscapePressed: (e) => { if (text !== "") text = ""; else e.accepted = false }
        }
        Row {
            id: hint
            visible: pv.meta.gh === false
            anchors { left: parent.left; leftMargin: 2; top: filt.bottom; topMargin: 10 }
            spacing: 6
            UiIcon { name: "git-pull-request"; size: 13; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
            Text { text: pv.meta.ghMissing ? "Install github-cli to see pull requests and issues" : "Run “gh auth login” to see pull requests and issues"
                   color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        }

        ListView {
            id: lv
            anchors { left: parent.left; right: parent.right; top: hint.visible ? hint.bottom : filt.bottom; bottom: foot.top; topMargin: 10 }
            clip: true; spacing: 2
            model: lm
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: false; cacheBuffer: 400
            C.ScrollBar.vertical: UiScrollBar {}
            HoverHandler { id: lvHover }
            Keys.onUpPressed: pv.move(-1)
            Keys.onDownPressed: pv.move(1)
            Keys.onReturnPressed: if (pv.selPath) pv.code(pv.selPath)
            Keys.onEnterPressed: if (pv.selPath) pv.code(pv.selPath)

            delegate: Rectangle {
                id: row
                required property var model
                readonly property bool sel: pv.selPath === model.path
                readonly property bool hot: rh.hovered
                width: lv.width - 8; height: 56; radius: t.r2
                color: sel ? Qt.alpha(t.accent, ma.pressed ? .20 : .13) : ma.pressed ? Qt.alpha(t.ink, .08) : hot ? Qt.alpha(t.ink, .045) : "transparent"
                Behavior on color { ColorAnimation { duration: t.fast } }
                HoverHandler { id: rh }
                MouseArea {
                    id: ma; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: { pv.select(row.model.path); lv.forceActiveFocus() }
                    onDoubleClicked: pv.code(row.model.path)
                }
                // selection dot
                Rectangle { visible: row.sel; width: 10; height: 10; radius: 5; color: Qt.alpha(t.accent, .25); anchors { left: parent.left; verticalCenter: parent.verticalCenter } }
                Rectangle { visible: row.sel; width: 4; height: 4; radius: 2; color: t.accent; anchors { left: parent.left; leftMargin: 3; verticalCenter: parent.verticalCenter } }

                // leading: live dev dot or repo glyph
                Item {
                    id: lead
                    width: 20; height: 20
                    anchors { left: parent.left; leftMargin: 14; top: parent.top; topMargin: 9 }
                    UiIcon { anchors.centerIn: parent; visible: !row.model.dev; name: row.model.git ? "folder-git-2" : "folder"; size: 16
                             color: row.sel ? t.accent : t.ink3 }
                    WorkGlowDot { anchors.centerIn: parent; visible: row.model.dev; tone: t.accent }
                }
                // line 1: name · stack · pin · dev port ……… relative time
                Row {
                    id: l1
                    anchors { left: lead.right; leftMargin: 10; right: trail.left; rightMargin: 8; verticalCenter: lead.verticalCenter }
                    spacing: 7
                    Text {
                        id: nm
                        width: Math.min(implicitWidth, l1.width - (stk.visible ? stk.width + 7 : 0) - (pinG.visible ? 21 : 0) - (devP.visible ? devP.width + 7 : 0))
                        text: row.model.name; elide: Text.ElideRight; color: t.ink
                        font.pixelSize: t.fsBody; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter
                    }
                    WorkChip { id: stk; visible: row.model.stack !== ""; text: row.model.stack; anchors.verticalCenter: parent.verticalCenter }
                    UiIcon { id: pinG; visible: row.model.pinned; name: "pin"; size: 12; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                    Text { id: devP; visible: row.model.dev; text: ":" + row.model.port; color: t.accent; font.family: t.mono; font.pixelSize: t.fsMicro
                           font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                }
                // line 2: branch · git badges · last commit
                Row {
                    id: l2
                    anchors { left: l1.left; right: trail.left; rightMargin: 8; top: l1.bottom; topMargin: 5 }
                    spacing: 10
                    clip: true
                    Row {
                        visible: row.model.branch !== ""; spacing: 4
                        UiIcon { name: "git-branch"; size: 12; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: row.model.branch; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsMicro; width: Math.min(implicitWidth, 110)
                               elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                    }
                    WorkStat { visible: row.model.dirty > 0; icon: "circle-dot"; text: String(row.model.dirty); tone: t.warning }
                    WorkStat { visible: row.model.ahead > 0; icon: "arrow-up"; text: String(row.model.ahead); tone: t.ink2 }
                    WorkStat { visible: row.model.behind > 0; icon: "arrow-down"; text: String(row.model.behind); tone: t.info }
                    WorkStat { visible: row.model.prs > 0; icon: "git-pull-request"; text: String(row.model.prs); tone: t.ink2 }
                    WorkStat { visible: row.model.issues > 0; icon: "circle-alert"; text: String(row.model.issues); tone: t.ink3 }
                    Text { text: row.model.msg || (row.model.git ? "No commits yet" : row.model.short); color: t.ink3; font.pixelSize: t.fsSmall
                           width: Math.max(0, l2.width - x); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                }
                // trailing: relative time, swapped for quick actions on hover (opacity only)
                Item {
                    id: trail
                    width: 96; anchors { right: parent.right; rightMargin: 8; top: parent.top; bottom: parent.bottom }
                    Text { anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                           text: (row.model.rel || "").replace(" ago", ""); color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                           font.features: { "tnum": 1 }; opacity: row.hot ? 0 : 1
                           Behavior on opacity { NumberAnimation { duration: t.fast } } }
                    Row {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        opacity: row.hot ? 1 : 0; enabled: row.hot
                        Behavior on opacity { NumberAnimation { duration: t.fast } }
                        UiIconButton { icon: "code-xml"; tip: "Open in VS Code"; box: 28; iconSize: 15; onClicked: pv.code(row.model.path) }
                        UiIconButton { icon: "terminal"; tip: "Terminal here"; box: 28; iconSize: 15; onClicked: { proj.terminal(row.model.path); win.hideWin() } }
                        UiIconButton { icon: row.model.pinned ? "pin-off" : "pin"; tip: row.model.pinned ? "Unpin" : "Pin to top"; box: 28; iconSize: 15
                                       onClicked: proj.togglePin(row.model.path) }
                    }
                }
            }
        }
        UiEmpty {
            visible: lm.count === 0
            anchors { horizontalCenter: lv.horizontalCenter; top: lv.top; topMargin: 60 }
            icon: filt.text.trim() !== "" ? "search" : "folder-git-2"
            text: filt.text.trim() !== "" ? "No project matches “" + filt.text.trim() + "”"
                 : (pv.meta.total || 0) === 0 ? "Looking for git projects…" : "Every project is hidden"
            hint: filt.text.trim() !== "" ? "Try a stack (astro, wordpress) or a branch name."
                 : (pv.meta.total || 0) === 0 ? "Repos in ~/Projects, ~/Documents, ~/dev and ~/code show up here with their branch, changes and dev server."
                 : "Hidden projects stay out of this list until you show them again."
            actionText: filt.text.trim() !== "" ? "Clear filter" : (pv.meta.hidden || 0) > 0 ? "Show all" : ""
            onAction: { if (filt.text.trim() !== "") filt.text = ""; else proj.unhideAll() }
        }
        Item {
            id: foot
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: visible ? 14 : 0 }
            visible: (pv.meta.hidden || 0) > 0
            height: visible ? 32 : 0
            Row {
                anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 8
                UiIcon { name: "eye-off"; size: 14; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                Text { text: pv.meta.hidden + " hidden"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            }
            UiButton { anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: "Show all"; size: "sm"; variant: "ghost"
                       onClicked: proj.unhideAll() }
        }
    }

    // ═════ detail instrument ═════
    Rectangle {
        id: dp
        anchors { left: left.right; leftMargin: 24; top: parent.top; bottom: parent.bottom; bottomMargin: 24 }
        width: pv.detW
        radius: t.r3
        color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
        UiBrackets { inset: 6; tone: pv.cur && pv.cur.dev ? Qt.alpha(t.accent, .6) : Qt.alpha(t.ink, .18) }

        UiEmpty { visible: !pv.cur; anchors.centerIn: parent; icon: "mouse-pointer-click"; text: "Select a project"
                  hint: "Its changes, recent commits and dev server appear here." }

        Flickable {
            id: dfl
            visible: !!pv.cur
            anchors { fill: parent; topMargin: 2; bottomMargin: 2 }
            contentHeight: dcol.height + 40
            clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: UiScrollBar {}
            WorkProjectDetail { id: dcol; x: 20; y: 18; width: dp.width - 40; p: pv.cur || ({}); det: pv.det }
        }
    }
}
