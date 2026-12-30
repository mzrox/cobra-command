// Clients: one job line. Tick = done · click = open · status pill or right-click = menu.
import QtQuick

Rectangle {
    id: jr
    property var pg
    property var job: ({})
    property bool showClient: false
    readonly property bool done: job.status === "done"
    readonly property bool tight: width < 400
    signal clicked()
    height: 42; radius: t.r2
    color: jma.pressed ? Qt.alpha(t.ink, .08) : jhh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
    Behavior on color { ColorAnimation { duration: t.fast } }
    HoverHandler { id: jhh; cursorShape: Qt.PointingHandCursor }
    MouseArea { id: jma; anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (e) => { if (e.button === Qt.RightButton) jr.pg.jobMenu(jr.job.cid, jr.job.id, jr); else jr.clicked() } }
    PlannerCheck { id: jc; x: 12; anchors.verticalCenter: parent.verticalCenter; checked: jr.done; warn: jr.job.dueTone < 0
                   onToggled: clients.setStatus(jr.job.cid, jr.job.id, checked ? "todo" : "done") }
    Text { id: ti; anchors { left: jc.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
           width: Math.min(implicitWidth, jt.x - x - 12 - (jr.showClient ? Math.min(140, cn.implicitWidth) + 10 : 0))
           text: jr.job.title || ""; color: jr.done ? t.ink2 : t.ink; font.pixelSize: t.fsBody; font.weight: jr.done ? Font.Normal : Font.Medium; elide: Text.ElideRight }
    Text { id: cn; visible: jr.showClient; anchors { left: ti.right; leftMargin: 10; right: jt.left; rightMargin: 12; baseline: ti.baseline }
           text: jr.job.client || ""; color: t.ink3; font.pixelSize: t.fsSmall; elide: Text.ElideRight }
    Row {
        id: jt; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } spacing: 12
        Text { visible: !jr.tight && jr.job.steps > 0 && !jr.done; text: jr.job.stepsDone + "/" + jr.job.steps; color: t.ink3; font.pixelSize: t.fsSmall
               font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
        Row { visible: !jr.tight && jr.job.files > 0; spacing: 3; anchors.verticalCenter: parent.verticalCenter
              UiIcon { name: "paperclip"; size: 12; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
              Text { text: jr.job.files || ""; color: t.ink3; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter } }
        ClientFace { visible: name !== ""; name: jr.job.who || ""; full: jr.width > 560; opacity: jr.done ? .6 : 1; anchors.verticalCenter: parent.verticalCenter }
        Text { visible: text !== ""; text: (jr.done ? jr.job.doneAt : jr.job.dueLabel) || ""; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter
               color: jr.job.dueTone < 0 ? t.danger : jr.job.dueTone > 0 ? t.warning : t.ink3 }
        ClientStatus { visible: !jr.done; compact: jr.tight; status: jr.job.status || "todo"; anchors.verticalCenter: parent.verticalCenter
                       onMenuRequested: (it) => jr.pg.statusMenu(jr.job.cid, jr.job.id, it) }
    }
}
