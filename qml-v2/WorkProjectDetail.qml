// Work › Projects detail column: identity, git state, actions, dev-server instrument, changes, recent commits.
import QtQuick

Column {
    id: dc
    property var p: ({})
    property var det: ({})
    readonly property var status: det.status || []
    readonly property var log: det.log || []
    readonly property string devLog: (det.dev || "").split("\n").filter(l => l.trim() !== "").join("\n")
    spacing: 20

    function statusTone(s) {
        const c = s.slice(0, 2)
        return c === "??" ? t.ink3 : c.indexOf("D") >= 0 ? t.danger : c.indexOf("A") >= 0 ? t.success : t.warning
    }

    // ── identity ──
    Column {
        width: parent.width; spacing: 6
        Item {
            width: parent.width; height: 30
            Row {
                anchors { left: parent.left; right: pinB.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                spacing: 8
                Text { id: ttl; text: dc.p.name || ""; color: t.ink; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold; elide: Text.ElideRight
                       width: Math.min(implicitWidth, parent.width - (stk.visible ? stk.width + 8 : 0)); anchors.verticalCenter: parent.verticalCenter }
                WorkChip { id: stk; visible: !!dc.p.stack; text: dc.p.stack || ""; anchors.verticalCenter: parent.verticalCenter }
            }
            UiIconButton { id: pinB; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                           icon: "pin"; active: !!dc.p.pinned; tip: dc.p.pinned ? "Unpin" : "Pin to top"
                           onClicked: proj.togglePin(dc.p.path) }
        }
        Text { width: parent.width; text: dc.p.short || ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; elide: Text.ElideMiddle }
        Flow {
            width: parent.width; spacing: 6; topPadding: 6
            UiBadge { visible: !!dc.p.branch; icon: "git-branch"; text: dc.p.branch || "" }
            UiBadge { visible: !!dc.p.git && dc.p.dirty > 0; icon: "circle-dot"; tone: "warning"; text: dc.p.dirty + (dc.p.dirty === 1 ? " change" : " changes") }
            UiBadge { visible: !!dc.p.git && dc.p.dirty === 0; icon: "check"; tone: "success"; text: "Clean" }
            UiBadge { visible: dc.p.ahead > 0; icon: "arrow-up"; text: dc.p.ahead + " ahead" }
            UiBadge { visible: dc.p.behind > 0; icon: "arrow-down"; tone: "info"; text: dc.p.behind + " behind" }
            UiBadge { visible: dc.p.prs > 0; icon: "git-pull-request"; text: dc.p.prs + (dc.p.prs === 1 ? " PR" : " PRs") }
            UiBadge { visible: dc.p.issues > 0; icon: "circle-alert"; text: dc.p.issues + (dc.p.issues === 1 ? " issue" : " issues") }
            UiBadge { visible: !dc.p.git; icon: "folder"; text: "Not a git repo" }
        }
    }

    // ── actions ──
    Row {
        spacing: 6
        UiButton { text: dc.width < 300 ? "VS Code" : "Open in VS Code"; icon: "code-xml"; variant: "primary"; onClicked: { proj.openCode(dc.p.path); win.hideWin() } }
        UiIconButton { icon: "terminal"; tip: "Terminal here"; box: 32; anchors.verticalCenter: parent.verticalCenter
                       onClicked: { proj.terminal(dc.p.path); win.hideWin() } }
        UiIconButton { icon: "folder-open"; tip: "Open folder"; box: 32; anchors.verticalCenter: parent.verticalCenter
                       onClicked: { proj.folder(dc.p.path); win.hideWin() } }
        UiIconButton { visible: !!dc.p.remote; icon: "globe"; tip: dc.p.github ? "Open on GitHub" : "Open remote"
                       box: 32; anchors.verticalCenter: parent.verticalCenter; onClicked: { proj.github(dc.p.path); win.hideWin() } }
        UiIconButton { visible: !!dc.p.upstream; icon: "arrow-down-to-line"; tip: "Pull (fast-forward only)"; box: 32
                       anchors.verticalCenter: parent.verticalCenter; onClicked: proj.pull(dc.p.path) }
    }

    // ── dev server instrument ──
    Rectangle {
        visible: !!dc.p.script
        width: parent.width; height: dv.height + 28; radius: t.r3
        readonly property bool live: !!dc.p.dev
        color: live ? Qt.alpha(t.accent, .06) : Qt.alpha(t.ink, .025)
        border.width: 1; border.color: live ? Qt.alpha(t.accent, .30) : t.line
        Behavior on color { ColorAnimation { duration: t.med } }
        Column {
            id: dv
            x: 14; y: 14; width: parent.width - 28; spacing: 10
            Item {
                width: parent.width; height: 20
                Row {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    WorkGlowDot { visible: !!dc.p.dev; anchors.verticalCenter: parent.verticalCenter }
                    UiIcon { visible: !dc.p.dev; name: "server"; size: 14; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "Dev server"; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                }
                Text { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                       text: dc.p.dev ? "running · :" + dc.p.port : "stopped"; color: dc.p.dev ? t.accent : t.ink3
                       font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
            }
            Text { width: parent.width; text: "$ " + (dc.p.pm || "npm") + " run " + (dc.p.script || "dev"); color: t.ink3
                   font.family: t.mono; font.pixelSize: t.fsMicro; elide: Text.ElideRight }
            Flow {
                width: parent.width; spacing: 6
                UiButton { size: "sm"; text: dc.p.dev ? "Stop" : "Start"; icon: dc.p.dev ? "square" : "play"; variant: dc.p.dev ? "secondary" : "primary"
                           onClicked: proj.devToggle(dc.p.path) }
                UiButton { size: "sm"; variant: "ghost"; text: "localhost:" + (dc.p.port || ""); icon: "external-link"
                           onClicked: { proj.openLocal(dc.p.path); win.hideWin() } }
                UiButton { visible: dc.devLog !== ""; size: "sm"; variant: "ghost"; text: "Full log"; icon: "scroll-text"; onClicked: proj.devLog(dc.p.path) }
            }
            Rectangle {
                visible: dc.devLog !== ""
                width: parent.width; height: lg.implicitHeight + 16; radius: t.r2
                color: Qt.alpha("black", .28); clip: true
                Text { id: lg; x: 10; y: 8; width: parent.width - 20; text: dc.devLog; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                       lineHeight: 1.25; wrapMode: Text.NoWrap; elide: Text.ElideRight; maximumLineCount: 8; textFormat: Text.PlainText }
            }
        }
    }

    // ── changes ──
    Column {
        visible: !!dc.p.git
        width: parent.width; spacing: 8
        Row {
            spacing: 8
            Text { text: "Changes"; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium }
            Text { visible: dc.status.length > 0; text: String(dc.status.length); color: t.ink3; font.pixelSize: t.fsBody; font.features: { "tnum": 1 } }
        }
        Text { visible: !!dc.det.loading; text: "Reading git status…"; color: t.ink3; font.pixelSize: t.fsSmall }
        Row {
            visible: !dc.det.loading && dc.status.length === 0; spacing: 6
            UiIcon { name: "circle-check-big"; size: 14; color: t.success; anchors.verticalCenter: parent.verticalCenter }
            Text { text: "Working tree clean"; color: t.ink2; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        }
        Repeater {
            model: dc.status.slice(0, 10)
            Row {
                required property string modelData
                width: dc.width; spacing: 8
                Text { text: modelData.slice(0, 2).trim() || "·"; width: 18; color: dc.statusTone(modelData); font.family: t.mono; font.pixelSize: t.fsMicro
                       font.weight: Font.Medium }
                Text { width: parent.width - 26; text: modelData.slice(3); color: t.ink2; font.family: t.mono; font.pixelSize: t.fsMicro; elide: Text.ElideMiddle }
            }
        }
        Text { visible: dc.status.length > 10; text: "+ " + (dc.status.length - 10) + " more"; color: t.ink3; font.pixelSize: t.fsSmall }
    }

    // ── recent commits ──
    Column {
        visible: dc.log.length > 0
        width: parent.width; spacing: 8
        Text { text: "Recent commits"; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium }
        Repeater {
            model: dc.log
            Item {
                required property var modelData
                width: dc.width; height: 20
                Text { id: hs; text: modelData.h; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter; width: 58 }
                Text { anchors { left: hs.right; right: rl.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                       text: modelData.msg; color: t.ink2; font.pixelSize: t.fsSmall; elide: Text.ElideRight }
                Text { id: rl; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                       text: (modelData.rel || "").replace(" ago", "").replace(/ minutes?/, "m").replace(/ hours?/, "h").replace(/ days?/, "d").replace(/ weeks?/, "w").replace(/ months?/, "mo").replace(/ years?/, "y")
                       color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 } }
            }
        }
    }

    UiDivider { width: parent.width }
    UiButton { text: "Hide from list"; icon: "eye-off"; size: "sm"; variant: "ghost"; confirm: true; onClicked: proj.hide(dc.p.path) }
}
