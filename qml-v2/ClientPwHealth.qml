// Clients → Password health: weak, reused and name-based passwords across every login (clients and Me). Checked on this
// laptop only, behind your PIN; shows problems, never a password. Click a login to open it and change it.
import QtQuick
import QtQuick.Controls.Basic as C

ClientDialog {
    id: ph
    property var d: ({rows: []})
    title: "Password health"
    icon: "shield-check"
    okText: "Done"
    hint: "Checked on this laptop only · nothing is sent anywhere"
    boxW: 680
    function start() { d = JSON.parse(clients.passwordHealth()); open = !d.locked }
    onAccepted: open = false
    readonly property var tone: ({bad: t.danger, ok: t.warning, good: t.success})

    Row {
        spacing: 10
        Repeater {
            model: [["bad", "Fix these", ph.d.bad], ["ok", "Could be stronger", ph.d.ok], ["good", "Strong", ph.d.good]]
            Rectangle {
                required property var modelData
                width: 180; height: 58; radius: t.r3; color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
                Column {
                    x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Text { text: parent.parent.modelData[1]; color: t.ink3; font.pixelSize: t.fsSmall }
                    Text { text: String(parent.parent.modelData[2] || 0); color: (parent.parent.modelData[2] || 0) ? ph.tone[parent.parent.modelData[0]] : t.ink3
                           font.family: t.mono; font.pixelSize: t.fsTitle }
                }
            }
        }
    }
    Text { visible: (ph.d.reusedGroups || 0) > 0; width: parent.width; wrapMode: Text.Wrap; color: t.ink2; font.pixelSize: t.fsSmall
           text: "Reused passwords are the biggest risk: if one site leaks, every login sharing it is open. Give each one its own." }
    ListView {
        width: parent.width; height: Math.min(340, contentHeight); clip: true; spacing: 2; model: ph.d.rows; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}
        delegate: UiRow {
            id: pr
            required property var modelData
            width: ListView.view.width - 8; dense: false
            icon: modelData.level === "good" ? "shield-check" : "shield-alert"; iconColor: ph.tone[modelData.level]
            title: modelData.label + (modelData.user ? "  ·  " + modelData.user : "")
            subtitle: (modelData.mine ? "Me · " : "") + modelData.client + (modelData.issues.length ? "  ·  " + modelData.issues.join(", ") : "  ·  no problems found")
            onClicked: { ph.open = false; clients.openThing(modelData.cid, "login", modelData.lid) }
        }
    }
    UiEmpty { visible: (ph.d.total || 0) === 0; anchors.horizontalCenter: parent.horizontalCenter; icon: "key-round"; text: "No saved passwords yet" }
}
