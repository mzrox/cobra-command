// One step the assistant took, as a mission-log line: status glyph · mono command · chevron; output in a dark inset.
// status "ask" turns it into an approval card (Allow / Allow all in this chat / Deny).
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: ts
    property var msg: ({})
    property string sid: ""
    property string herName: "COBRA"
    property bool busy: false
    property bool pageActive: false
    property bool open: false
    signal toggled()

    readonly property string st: msg.status || (msg.code === undefined || msg.code === 0 ? "ok" : "err")
    readonly property bool asking: st === "ask"
    readonly property bool running: st === "running"
    readonly property bool stale: running && !busy                     // left "running" by a reply that was stopped
    readonly property string out: msg.content || ""
    readonly property bool canOpen: !asking && !running && out !== "" && st !== "denied"
    readonly property var glyph: ({ok: "circle-check", err: "circle-x", ask: "shield-alert", denied: "ban", running: "loader-circle"})
    readonly property var label: ({ok: "done", err: "failed", ask: "needs approval", denied: "denied", running: "running"})
    readonly property string raw: msg.cmd || msg.tool || ""
    readonly property bool shell: raw.startsWith("$ ") || msg.tool === undefined      // run_command, or a Run from a code block
    readonly property string cmdText: raw.replace(/^\$\s*/, "")
    readonly property color tone: st === "ok" ? t.success : st === "err" ? t.danger : st === "ask" ? t.warning : st === "running" ? t.accent : t.ink4

    implicitHeight: asking ? card.height : line.height + (outBox.visible ? outBox.height + 6 : 0)

    // ── log line ──
    Rectangle {
        id: line
        visible: !ts.asking
        width: parent.width; height: 32
        radius: t.r2
        color: lm.pressed && ts.canOpen ? Qt.alpha(t.ink, .07) : lh.hovered && ts.canOpen ? Qt.alpha(t.ink, .04) : "transparent"
        Behavior on color { ColorAnimation { duration: t.fast } }
        UiIcon {
            id: gl
            x: 8; anchors.verticalCenter: parent.verticalCenter
            name: ts.stale ? "circle-dashed" : (ts.glyph[ts.st] || "circle"); size: 14; color: ts.stale ? t.ink4 : ts.tone
            RotationAnimator on rotation { running: ts.running && ts.busy && ts.pageActive && !cfg.reduceMotion; from: 0; to: 360; duration: 900; loops: Animation.Infinite }
        }
        Text {
            id: prompt
            anchors { left: gl.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
            text: ts.shell ? "$" : "›"; color: t.ink4; font.family: t.mono; font.pixelSize: t.fsSmall
        }
        Text {
            anchors { left: prompt.right; leftMargin: 6; right: meta.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: ts.cmdText
            color: ts.st === "denied" ? t.ink4 : t.ink2
            font.family: t.mono; font.pixelSize: t.fsSmall; font.strikeout: ts.st === "denied"
            elide: Text.ElideRight; textFormat: Text.PlainText
        }
        Row {
            id: meta
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6
            Text { text: ts.stale ? "interrupted" : (ts.label[ts.st] || ""); color: ts.st === "err" ? t.danger : t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                   anchors.verticalCenter: parent.verticalCenter }
            UiIcon { visible: ts.canOpen; name: ts.open ? "chevron-down" : "chevron-right"; size: 13; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
        }
        HoverHandler { id: lh; cursorShape: ts.canOpen ? Qt.PointingHandCursor : Qt.ArrowCursor }
        MouseArea { id: lm; anchors.fill: parent; enabled: ts.canOpen; onClicked: ts.toggled() }
    }

    // ── output inset ──
    Rectangle {
        id: outBox
        visible: ts.open && ts.canOpen
        anchors { top: line.bottom; topMargin: 6 }
        x: 30; width: parent.width - 30
        height: Math.min(outT.contentHeight + 52, 300)
        radius: t.r3; color: t.bg; border.width: 1; border.color: t.line
        clip: true
        Flickable {
            id: of
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: bar.top; margins: 10; rightMargin: 4 }
            contentHeight: outT.contentHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: UiScrollBar {}
            TextEdit {
                id: outT; width: of.width - 12
                text: ts.out; readOnly: true; selectByMouse: true; textFormat: TextEdit.PlainText
                wrapMode: TextEdit.WrapAnywhere; color: ts.st === "err" ? Qt.lighter(t.danger, 1.25) : t.ink2
                font.family: t.mono; font.pixelSize: t.fsSmall - 1
                selectionColor: Qt.alpha(t.accent, .40); selectedTextColor: t.ink
            }
        }
        Item {
            id: bar
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 32
            Rectangle { width: parent.width; height: 1; color: t.line }
            Text { anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                   text: ts.out.split("\n").length + " lines" + (ts.msg.code !== undefined ? " · exit " + ts.msg.code : "")
                   color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 } }
            Row {
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                spacing: 2
                UiButton { text: "Explain"; icon: "sparkles"; variant: "ghost"; size: "sm"; height: 24; enabled: !ts.busy && ts.sid !== ""
                           onClicked: ai.explainOutput(ts.sid, "") }
                UiIconButton { icon: "copy"; tip: "Copy output"; box: 24; iconSize: 13; onClicked: { sys.copy(ts.out); win.say("Copied") } }
            }
        }
    }

    // ── approval card ──
    Rectangle {
        id: card
        visible: ts.asking
        width: parent.width; height: cc.height + 32
        radius: t.r3
        color: Qt.alpha(t.warning, .06)
        border.width: 1; border.color: Qt.alpha(t.warning, .35)
        UiBrackets { tone: Qt.alpha(t.warning, .75); inset: 5; len: 8 }
        Column {
            id: cc
            x: 16; y: 16; width: parent.width - 32
            spacing: 12
            Row {
                spacing: 8
                UiIcon { name: "shield-alert"; size: 16; color: t.warning; anchors.verticalCenter: parent.verticalCenter }
                Text { text: "Approval needed"; color: t.ink; font.family: t.sans; font.pixelSize: t.fsHeading; font.weight: Font.DemiBold
                       anchors.verticalCenter: parent.verticalCenter }
                Text { text: "· " + ts.herName + " wants to run this"; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsBody
                       anchors.verticalCenter: parent.verticalCenter }
            }
            Rectangle {
                width: parent.width; height: cmdT.contentHeight + 20; radius: t.r2; color: t.bg
                Text { x: 12; y: 10; text: ts.shell ? "$" : "›"; color: t.ink4; font.family: t.mono; font.pixelSize: t.fsSmall }
                TextEdit {
                    id: cmdT
                    x: 28; y: 10; width: parent.width - 40
                    text: ts.cmdText; readOnly: true; selectByMouse: true; textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.WrapAnywhere; color: t.ink; font.family: t.mono; font.pixelSize: t.fsSmall
                    selectionColor: Qt.alpha(t.accent, .40); selectedTextColor: t.ink
                }
            }
            Row {
                spacing: 8
                UiButton { id: allowBtn; text: "Allow"; icon: "check"; variant: "primary"; size: "sm"; activeFocusOnTab: true
                           onClicked: ai.approve(ts.sid, ts.msg.aid, "allow") }
                UiButton { text: "Allow all in this chat"; size: "sm"; activeFocusOnTab: true
                           onClicked: ai.approve(ts.sid, ts.msg.aid, "always") }
                UiButton { text: "Deny"; icon: "ban"; variant: "danger"; size: "sm"; activeFocusOnTab: true
                           onClicked: ai.approve(ts.sid, ts.msg.aid, "deny") }
            }
        }
    }
}
