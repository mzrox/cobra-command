// Clients → Weekly report: the last 7 days in plain text (done · in progress · waiting). "Everyone" for your boss, or one
// client's own update to send them. Edit it here if you like, then Copy.
import QtQuick
import QtQuick.Controls.Basic as C

ClientDialog {
    id: wr
    property var people: []
    property string cid: ""
    title: "Weekly report"
    icon: "clipboard-list"
    okText: "Copy"
    hint: "Last 7 days · edit before copying if you like · Esc closes"
    boxW: 640
    function start(id) {
        people = JSON.parse(clients.reportClients()); pick(id || ""); open = true
    }
    function pick(id) { cid = id; ta.text = clients.weekReport(id) }
    onAccepted: { clients.copyText(ta.text, cid ? "update" : "report"); open = false }

    Flow {
        width: parent.width; spacing: 6
        Repeater {
            model: [{id: "", name: "Everyone", done: -1}].concat(wr.people)
            Rectangle {
                id: ch
                required property var modelData
                readonly property bool cur: wr.cid === modelData.id
                width: cl.implicitWidth + 22; height: 28; radius: 14
                color: cur ? Qt.alpha(t.accent, .16) : chh.hovered ? Qt.alpha(t.ink, .08) : Qt.alpha(t.ink, .04)
                border.width: 1; border.color: cur ? Qt.alpha(t.accent, .5) : "transparent"
                Text { id: cl; anchors.centerIn: parent; color: ch.cur ? t.ink : t.ink2; font.pixelSize: t.fsSmall
                       text: ch.modelData.done < 0 ? "Everyone (for your boss)" : ch.modelData.name + (ch.modelData.done ? "  ·  " + ch.modelData.done + " done" : "") }
                HoverHandler { id: chh; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; onClicked: wr.pick(ch.modelData.id) }
            }
        }
    }
    Rectangle {
        width: parent.width; height: Math.min(360, Math.max(160, ta.implicitHeight + 4)); radius: t.r3
        color: Qt.alpha(t.ink, .03); border.width: 1; border.color: ta.activeFocus ? Qt.alpha(t.accent, .55) : t.line
        C.ScrollView {
            anchors.fill: parent
            C.TextArea {
                id: ta
                background: null; wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
                color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody; selectByMouse: true
                selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                leftPadding: 14; rightPadding: 14; topPadding: 12; bottomPadding: 12
            }
        }
    }
}
