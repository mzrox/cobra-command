// Clients block: jobs. Open ones first, finished ones folded behind one line.
import QtQuick

Column {
    id: jb
    property var pg
    property bool showDone: false
    readonly property int nDone: (pg.d.jobs || []).filter(j => j.status === "done").length
    readonly property int nOpen: (pg.d.jobs || []).length - nDone
    width: parent ? parent.width : 0
    Repeater {
        model: jb.pg.jobsM
        ClientJobRow { required property var model; width: jb.width; pg: jb.pg; job: model; visible: !done || jb.showDone; onClicked: jb.pg.openItem("job", model.id) }
    }
    Text { visible: jb.nOpen === 0; x: 12; height: 40; verticalAlignment: Text.AlignVCenter; width: parent.width - 24; elide: Text.ElideRight
           text: jb.nDone ? "Nothing open" : "No jobs yet. Type one in the box above."; color: t.ink3; font.pixelSize: t.fsBody }
    UiButton { visible: jb.nDone > 0; text: jb.showDone ? "Hide finished" : jb.nDone + " finished"; icon: jb.showDone ? "chevron-down" : "chevron-right"; size: "sm"; variant: "ghost"; onClicked: jb.showDone = !jb.showDone }
}
