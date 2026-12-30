// Composer docked at the bottom: an instrument-panel bar (corner brackets, signal line when focused).
// Attach (picker / drop / Ctrl+V image) · dictate · text (Enter sends, Shift+Enter newline, ↑ on empty recalls) · send / stop.
import QtQuick
import QtQuick.Controls.Basic as C

Rectangle {
    id: cp
    property var page
    property alias input: ta
    readonly property bool focused: ta.activeFocus
    readonly property bool ready: ta.text.trim() !== "" || page.attach.length > 0
    function focusInput() { ta.forceActiveFocus() }
    function setText(s) { ta.text = s; ta.forceActiveFocus(); ta.cursorPosition = ta.length }

    height: col.height + 20
    radius: t.r3
    color: focused ? Qt.lighter(t.raised, 1.04) : t.raised
    border.width: 1
    border.color: focused ? Qt.alpha(t.accent, .40) : t.line
    Behavior on color { ColorAnimation { duration: t.fast } }
    Behavior on border.color { ColorAnimation { duration: t.fast } }
    UiBrackets { inset: -5; len: 8; tone: cp.focused ? Qt.alpha(t.accent, .8) : Qt.alpha(t.ink, .20) }

    // signal line: lights under the bar while focused
    Rectangle {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
        width: parent.width - 2 * t.r3; height: 1
        opacity: cp.focused ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: t.med } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 0.5; color: t.accent }
            GradientStop { position: 1; color: "transparent" }
        }
    }

    Column {
        id: col
        x: 8; y: 10; width: parent.width - 16
        spacing: 8

        Row {                                             // this chat is handed to a team
            visible: cp.page.team !== ""
            leftPadding: 4; spacing: 6
            Rectangle {
                height: 26; radius: 13; width: tr.implicitWidth + 16
                color: Qt.alpha(t.accent, .16); border.width: 1; border.color: Qt.alpha(t.accent, .40)
                Row {
                    id: tr; anchors.centerIn: parent; spacing: 6
                    UiIcon { name: "users"; size: 13; color: t.accent; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: cp.page.teamName; color: t.ink; font.family: t.sans; font.pixelSize: t.fsSmall
                           anchors.verticalCenter: parent.verticalCenter }
                    UiIconButton { icon: "x"; box: 18; iconSize: 11; tip: "Back to just " + cp.page.herName
                                   anchors.verticalCenter: parent.verticalCenter; onClicked: cp.page.setTeam("") }
                }
            }
        }

        Flow {                                            // attachments waiting to be sent
            visible: cp.page.attach.length > 0
            width: parent.width; spacing: 6
            leftPadding: 4
            Repeater {
                model: cp.page.attach
                AssistantFile { required property var modelData; required property int index; file: modelData; removable: true
                                onRemove: cp.page.attach = cp.page.attach.filter((_, i) => i !== index) }
            }
        }

        Item {
            width: parent.width
            height: Math.min(Math.max(ta.implicitHeight, 36), 168)
            Row {
                id: lead
                anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 3 }
                spacing: 2
                UiIconButton { icon: "paperclip"; tip: "Attach files — or paste / drop them"; onClicked: ai.pickFiles() }
                UiIconButton { id: teamB; icon: "users"; tip: "Teams: hand this chat to a team of models"
                               tint: cp.page.team !== "" ? t.accent : (hovered ? t.ink : t.ink2)
                               onClicked: cp.page.openTeamMenu(teamB) }
                UiIconButton {
                    id: mic
                    readonly property bool rec: voice.state === "listening"
                    readonly property bool busyV: voice.state === "transcribing"
                    icon: rec ? "square" : busyV ? "loader-circle" : "mic"
                    tint: rec ? t.danger : busyV ? t.accent : (hovered ? t.ink : t.ink2)
                    color: rec ? Qt.alpha(t.danger, .16) : down ? Qt.alpha(t.ink, .10) : hovered ? Qt.alpha(t.ink, .07) : "transparent"
                    tip: rec ? "Stop and insert" : "Dictate (" + voice.hotkey + ")"
                    onClicked: voice.toggle("composer")
                }
            }
            C.ScrollView {
                id: sv
                anchors { left: lead.right; leftMargin: 4; right: trail.left; rightMargin: 8; top: parent.top; bottom: parent.bottom }
                C.ScrollBar.vertical: UiScrollBar {}
                C.TextArea {
                    id: ta
                    background: null
                    wrapMode: C.TextArea.Wrap
                    topPadding: 9; bottomPadding: 9; leftPadding: 4; rightPadding: 4
                    color: t.ink; font.family: t.sans; font.pixelSize: t.fsHeading
                    placeholderText: cp.page.team !== "" ? "Give " + cp.page.teamName + " a goal…" : "Tell " + cp.page.herName + " what to do…"
                    placeholderTextColor: t.ink3
                    selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                    Keys.onPressed: (e) => {
                        if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) { cp.page.send(); e.accepted = true }
                        else if (e.key === Qt.Key_V && (e.modifiers & Qt.ControlModifier)) {
                            const p = ai.pasteImage()
                            if (p !== "") { cp.page.addFile(p); e.accepted = true }
                        }
                        else if (e.key === Qt.Key_Up && ta.text === "" && !(e.modifiers & Qt.ShiftModifier)) {
                            const last = cp.page.lastUserText(); if (last !== "") { cp.setText(last); e.accepted = true }
                        }
                    }
                }
            }
            Row {
                id: trail
                anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 2 }
                spacing: 8
                Row {
                    spacing: 4
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: cp.focused && cp.ready && !cp.page.busy ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: t.fast } }
                    UiKbd { keys: "↵"; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "send"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter }
                }
                // send ↔ stop
                Rectangle {
                    id: sendBtn
                    readonly property bool stop: cp.page.busy && !cp.ready
                    readonly property bool on: stop || cp.ready
                    readonly property bool hovered: sh.hovered && on
                    width: 34; height: 34; radius: t.r2
                    color: stop ? (sm.pressed ? Qt.alpha(t.ink, .18) : hovered ? Qt.alpha(t.ink, .14) : Qt.alpha(t.ink, .09))
                         : on ? (sm.pressed ? t.accentLo : hovered ? t.accentHi : t.accent) : Qt.alpha(t.ink, .06)
                    scale: sm.pressed && on ? 0.94 : 1
                    Behavior on color { ColorAnimation { duration: t.fast } }
                    Behavior on scale { NumberAnimation { duration: t.fast; easing.type: Easing.OutQuart } }
                    UiIcon { anchors.centerIn: parent; name: sendBtn.stop ? "square" : "arrow-up"; size: sendBtn.stop ? 13 : 17
                             color: sendBtn.stop ? t.ink : sendBtn.on ? t.onAccent : t.ink4 }
                    HoverHandler { id: sh; cursorShape: sendBtn.on ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    MouseArea { id: sm; anchors.fill: parent; enabled: sendBtn.on; onClicked: sendBtn.stop ? ai.stop() : cp.page.send() }
                    UiTooltip { target: sendBtn; above: true; text: sendBtn.stop ? "Stop" : "Send  (Enter)"; shown: sendBtn.hovered }
                }
            }
        }
    }

    Connections {
        target: voice
        function onDictated(text, where) {
            if (where !== "composer") return
            const p = ta.cursorPosition, before = ta.text.slice(0, p)
            ta.insert(p, (before !== "" && !/\s$/.test(before) ? " " : "") + text)
            ta.forceActiveFocus()
        }
    }
}
