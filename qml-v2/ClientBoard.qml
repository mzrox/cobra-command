// Clients › Job board: every job in four lanes. Drag a card to another lane to change its status; click opens the client.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: bd
    property var jobs: []
    property bool active: false
    property string who: "*"                             // only this person's jobs ("" = mine, "*" = everyone)
    property string _raw: ""
    property var dragJob: null
    property string overLane: ""
    signal openJob(string cid, string jid)
    readonly property var lanes: [["todo", "To do", "circle"], ["doing", "Working", "circle-dot"], ["waiting", "Waiting on them", "hourglass"], ["done", "Done", "circle-check"]]
    readonly property var empties: ({todo: "Nothing queued", doing: "Drag a job here when you start it", waiting: "Jobs that need an answer", done: "Finished jobs land here"})
    function tone(k) { return k === "doing" ? t.accent : k === "waiting" ? t.warning : k === "done" ? t.success : t.ink3 }
    function reload() { const j = clients.board(); if (j !== _raw) { _raw = j; jobs = JSON.parse(j) } }
    onActiveChanged: if (active) reload()
    Component.onCompleted: reload()
    Connections { target: clients; enabled: bd.active; function onChanged() { bd.reload() } }

    readonly property real gap: 14
    readonly property real laneW: (width - pad * 2 - gap * 3) / 4
    property int pad: 0

    Row {
        x: bd.pad; height: parent.height - 20; spacing: bd.gap
        Repeater {
            model: bd.lanes
            Rectangle {
                id: lane
                required property var modelData
                readonly property string key: modelData[0]
                readonly property var mine: bd.jobs.filter(j => j.status === key && (bd.who === "*" || j.who === bd.who))
                readonly property bool target: bd.overLane === key && bd.dragJob && bd.dragJob.status !== key
                width: bd.laneW; height: parent.height; radius: t.r3
                color: target ? Qt.alpha(bd.tone(key), .08) : Qt.alpha(t.ink, .022)
                border.width: 1; border.color: target ? Qt.alpha(bd.tone(key), .5) : t.line
                Behavior on color { ColorAnimation { duration: t.fast } }
                Row {
                    id: lh; x: 14; y: 13; spacing: 8
                    UiIcon { name: lane.modelData[2]; size: 14; color: bd.tone(lane.key); anchors.verticalCenter: parent.verticalCenter }
                    Text { text: lane.modelData[1]; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: String(lane.mine.length); color: t.ink3; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                }
                Text { visible: lane.mine.length === 0; anchors { top: lh.bottom; topMargin: 24; horizontalCenter: parent.horizontalCenter } width: parent.width - 36
                       text: bd.empties[lane.key]; color: t.ink3; font.pixelSize: t.fsSmall; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter }
                ListView {
                    anchors { left: parent.left; right: parent.right; top: lh.bottom; bottom: parent.bottom; margins: 8; topMargin: 12 }
                    clip: true; spacing: 6; boundsBehavior: Flickable.StopAtBounds
                    interactive: !bd.dragJob
                    C.ScrollBar.vertical: UiScrollBar {}
                    model: lane.mine
                    delegate: Rectangle {
                        id: card
                        required property var modelData
                        readonly property bool lifted: !!bd.dragJob && bd.dragJob.id === modelData.id
                        width: ListView.view.width; height: cc.implicitHeight + 22; radius: t.r2
                        color: ch.hovered ? Qt.lighter(t.raised, 1.12) : t.raised
                        opacity: lifted ? .35 : 1
                        Behavior on color { ColorAnimation { duration: t.fast } }
                        Column {
                            id: cc; x: 12; y: 11; width: parent.width - 24; spacing: 6
                            Text { width: parent.width; text: card.modelData.title; color: lane.key === "done" ? t.ink2 : t.ink; font.pixelSize: t.fsBody; wrapMode: Text.Wrap
                                   maximumLineCount: 3; elide: Text.ElideRight; lineHeight: 1.15 }
                            Item {
                                width: parent.width; height: card.modelData.who ? 18 : 14
                                Text { anchors { left: parent.left; right: cm.left; rightMargin: 8; verticalCenter: parent.verticalCenter } text: card.modelData.client
                                       color: t.ink3; font.pixelSize: t.fsSmall; elide: Text.ElideRight }
                                Row {
                                    id: cm; anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 8
                                    ClientFace { visible: name !== ""; name: card.modelData.who; size: 18; anchors.verticalCenter: parent.verticalCenter }
                                    Text { visible: card.modelData.steps > 0 && lane.key !== "done"; text: card.modelData.stepsDone + "/" + card.modelData.steps; color: t.ink3; anchors.verticalCenter: parent.verticalCenter
                                           font.pixelSize: t.fsMicro; font.features: { "tnum": 1 } }
                                    Text { visible: text !== ""; text: lane.key === "done" ? card.modelData.doneAt : card.modelData.dueLabel; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter
                                           color: card.modelData.dueTone < 0 ? t.danger : card.modelData.dueTone > 0 ? t.warning : t.ink3 }
                                }
                            }
                        }
                        HoverHandler { id: ch; cursorShape: bd.dragJob ? Qt.ClosedHandCursor : Qt.PointingHandCursor }
                        MouseArea {
                            anchors.fill: parent; preventStealing: true
                            property point p0
                            function lane_at(m) { const x = mapToItem(bd, m.x, m.y).x - bd.pad; return bd.lanes[Math.max(0, Math.min(3, Math.floor(x / (bd.laneW + bd.gap))))][0] }
                            onPressed: (m) => p0 = Qt.point(m.x, m.y)
                            onPositionChanged: (m) => {
                                if (!bd.dragJob && Math.hypot(m.x - p0.x, m.y - p0.y) > 8) bd.dragJob = card.modelData
                                if (bd.dragJob) { const p = mapToItem(bd, m.x, m.y); ghost.x = p.x - 20; ghost.y = p.y - 16; bd.overLane = lane_at(m) }
                            }
                            onReleased: (m) => {
                                const j = bd.dragJob, to = bd.overLane
                                bd.dragJob = null; bd.overLane = ""
                                if (!j) bd.openJob(card.modelData.cid, card.modelData.id)
                                else if (j.status !== to) clients.setStatus(j.cid, j.id, to)
                            }
                            onCanceled: { bd.dragJob = null; bd.overLane = "" }
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        id: ghost
        visible: !!bd.dragJob
        width: bd.laneW - 16; height: 40; radius: t.r2; color: t.overlay; border.width: 1; border.color: Qt.alpha(t.accent, .6)
        Text { anchors { fill: parent; leftMargin: 12; rightMargin: 12 } verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
               text: bd.dragJob ? bd.dragJob.title : ""; color: t.ink; font.pixelSize: t.fsBody }
    }
}
