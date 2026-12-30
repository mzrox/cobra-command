// One conversation item: your message (right bubble), her reply (no bubble, markdown), a step she took (mission log),
// or a desktop action plan. Hover actions fade in (opacity only — nothing reflows).
import QtQuick

Item {
    id: m
    property var msg: ({})
    property int idx: 0
    property string prevRole: ""
    property var page                                     // PageAssistant root (state + helpers)
    readonly property bool mine: msg.role === "user"
    readonly property bool tool: msg.role === "tool"
    readonly property bool note: msg.kind === "note"
    readonly property bool action: !!msg.steps
    readonly property bool err: !mine && !tool && (msg.content || "").startsWith("!")
    readonly property bool fresh: (msg.t || 0) > Date.now() / 1000 - 3
    // rhythm: steps of one turn sit tight; a new turn gets air
    readonly property int gapAbove: prevRole === "" ? 0 : (tool && (prevRole === "tool" || prevRole === "note")) || (note && prevRole === "tool") ? 4
                                  : mine ? 28 : 14
    implicitHeight: gapAbove + body.height
    HoverHandler { id: hov }

    function stamp(ts) {
        if (!ts) return ""
        const d = new Date(ts * 1000), n = new Date()
        return d.toDateString() === n.toDateString() ? Qt.formatTime(d, "HH:mm") : Qt.formatDateTime(d, "d MMM HH:mm")
    }
    function shortModel(s) { if (!s) return ""; const p = s.split(" · "); return page.prettyModel(p.length > 1 ? p[1] : p[0]) }

    Item {
        id: body
        y: m.gapAbove
        width: parent.width
        height: branch.item ? branch.item.height : 0
        opacity: m.fresh ? 0 : 1
        Component.onCompleted: if (m.fresh && !cfg.reduceMotion) fade.start(); else opacity = 1
        NumberAnimation { id: fade; target: body; property: "opacity"; to: 1; duration: t.slow; easing.type: Easing.OutQuart }
        Loader { id: branch; width: parent.width; sourceComponent: m.mine ? youC : m.tool ? toolC : herC }
    }
    // only what's hovered gets its action buttons (created on first hover, then kept)
    property bool hoveredOnce: false
    readonly property bool showActs: hov.hovered || voice.speakingKey === String(msg.t)
    onShowActsChanged: if (showActs) hoveredOnce = true

    // ── you ──
    Component {
        id: youC
        Column {
            id: you
            width: parent ? parent.width : 0
            spacing: 6
            Flow {
                visible: !!m.msg.files
                anchors.right: parent.right
                width: Math.min(parent.width * 0.8, 520); layoutDirection: Qt.RightToLeft; spacing: 6
                Repeater { model: m.mine ? (m.msg.files || []) : []; AssistantFile { required property var modelData; file: modelData } }
            }
            Item {
                visible: (m.msg.content || "") !== ""
                width: parent.width; height: bubble.height
                Rectangle {
                    id: bubble
                    anchors.right: parent.right
                    width: Math.min(meas.implicitWidth + 28, parent.width * 0.78)
                    height: ut.contentHeight + 20
                    radius: t.r3
                    color: t.raised
                    Text { id: meas; visible: false; text: m.msg.content || ""; font: ut.font; textFormat: Text.PlainText }
                    TextEdit {
                        id: ut
                        x: 14; y: 10; width: parent.width - 28
                        text: m.msg.content || ""; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText; color: t.ink; font.family: t.sans; font.pixelSize: t.fsHeading
                        selectionColor: Qt.alpha(t.accent, .40); selectedTextColor: t.ink
                    }
                }
                // actions float left of the bubble — no layout cost
                Loader {
                    active: m.hoveredOnce
                    anchors { right: bubble.left; rightMargin: 6; top: bubble.top; topMargin: Math.max(0, (Math.min(bubble.height, 40) - 26) / 2) }
                    opacity: m.showActs ? 1 : 0
                    enabled: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: t.fast } }
                    sourceComponent: Row {
                    spacing: 2
                    Text { text: m.stamp(m.msg.t); color: t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter
                           rightPadding: 4 }
                    UiIconButton { icon: "pencil"; tip: "Edit & resend"; box: 26; iconSize: 13; onClicked: m.page.editResend(m.msg.content || "") }
                    UiIconButton { icon: "copy"; tip: "Copy"; box: 26; iconSize: 13; onClicked: m.page.copy(m.msg.content || "") }
                    AssistantDeleteButton { box: 26; iconSize: 13; onConfirmed: ai.deleteMessage(m.page.sid, m.idx) }
                    }
                }
            }
        }
    }

    // ── a step she took ──
    Component {
        id: toolC
        AssistantToolStep {
            width: parent ? parent.width : 0
            msg: m.msg
            sid: m.page.sid; herName: m.page.herName; busy: m.page.busy; pageActive: m.page.active
            open: !!m.page.expanded[m.msg.t]
            onToggled: m.page.toggleExpanded(m.msg.t)
        }
    }

    // ── her ──
    Component {
        id: herC
        Column {
            width: parent ? parent.width : 0
            spacing: 8

            Loader {                                          // error reply: icon + text, not colour alone
                active: m.err; visible: active
                width: parent.width
                sourceComponent: Row {
                spacing: 8
                UiIcon { name: "circle-alert"; size: 15; color: t.danger; y: 2 }
                Text { width: parent.width - 24; text: (m.msg.content || "").replace(/^!\s*/, ""); color: t.danger; wrapMode: Text.Wrap
                       font.family: t.sans; font.pixelSize: t.fsHeading; textFormat: Text.PlainText }
                }
            }
            AssistantMarkdown {
                visible: !m.err && !m.action
                width: parent.width
                content: m.err || m.action ? "" : (m.msg.content || "")
                cmds: m.msg.cmds || []
                sid: m.page.sid
                dim: m.note
                ink: m.note ? t.ink3 : t.ink
            }

            // desktop action plan (skills / quick actions)
            Loader {
                active: m.action; visible: active
                width: parent.width
                sourceComponent: Rectangle {
                width: parent ? parent.width : 0; height: ac.height + 28
                radius: t.r3
                color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
                UiBrackets { inset: 5; len: 8; tone: m.msg.status ? Qt.alpha(t.ink, .22) : Qt.alpha(t.accent, .7) }
                Column {
                    id: ac
                    x: 16; y: 14; width: parent.width - 32
                    spacing: 8
                    Row {
                        spacing: 8
                        UiIcon { name: m.msg.status ? "circle-check" : "list-checks"; size: 15; color: m.msg.status ? t.success : t.accent; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: (m.msg.content || "").replace(/\*\*/g, ""); color: t.ink; font.family: t.sans; font.pixelSize: t.fsHeading
                               font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Repeater {
                        model: m.action ? (m.msg.stepsText || []) : []
                        Row {
                            required property var modelData
                            required property int index
                            spacing: 10
                            Text { width: 18; text: String(index + 1).padStart(2, "0"); color: t.ink4; font.family: t.mono; font.pixelSize: t.fsSmall
                                   font.features: { "tnum": 1 } }
                            Text { width: ac.width - 28; text: modelData; color: t.ink2; font.family: t.sans; font.pixelSize: t.fsBody; wrapMode: Text.Wrap }
                        }
                    }
                    Row {
                        spacing: 8
                        topPadding: 4
                        UiButton { visible: !m.msg.status; text: "Do it"; icon: "play"; variant: "primary"; size: "sm"
                                   onClicked: ai.runCard(m.page.sid, m.idx) }
                        Text { visible: !!m.msg.status; text: m.msg.status || ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall
                               width: ac.width; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                    }
                }
                }
            }

            // meta + hover actions (height reserved; actions fade in)
            Item {
                visible: !m.note
                width: parent.width; height: 26
                Row {
                    id: metaRow
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    UiBadge { visible: m.msg.kind === "memory"; text: "Saved"; icon: "brain"; tone: "neutral"; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: [m.shortModel(m.msg.model), m.stamp(m.msg.t)].filter(x => x).join(" · ")
                           color: t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter }
                }
                Loader {
                    active: m.hoveredOnce
                    anchors { left: metaRow.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    opacity: m.showActs ? 1 : 0
                    enabled: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: t.fast } }
                    sourceComponent: Row {
                    spacing: 2
                    UiIconButton { icon: "copy"; tip: "Copy"; box: 26; iconSize: 13; onClicked: m.page.copy(m.msg.content || "") }
                    UiIconButton {
                        readonly property bool talking: voice.speakingKey === String(m.msg.t)
                        icon: talking ? "square" : "volume-2"; active: talking; tip: talking ? "Stop speaking" : "Read aloud"; box: 26; iconSize: 13
                        onClicked: voice.speak(m.msg.content || "", String(m.msg.t))
                    }
                    UiIconButton { visible: m.idx === m.page.lastA && !m.page.busy; icon: "rotate-ccw"; tip: "Try again"; box: 26; iconSize: 13
                                   onClicked: m.page.retry() }
                    AssistantDeleteButton { box: 26; iconSize: 13; onConfirmed: ai.deleteMessage(m.page.sid, m.idx) }
                    }
                }
            }
        }
    }
}
