// Clients: job status pill. Click opens the status menu → picked(status).
import QtQuick

Rectangle {
    id: cs
    property string status: "todo"
    property bool interactive: true
    property bool compact: false                          // icon only, for narrow columns
    readonly property var names: ({todo: "To do", doing: "Working", waiting: "Waiting", done: "Done"})
    readonly property var icons: ({todo: "circle", doing: "circle-dot", waiting: "hourglass", done: "circle-check"})
    readonly property color tone: status === "doing" ? t.accent : status === "waiting" ? t.warning : status === "done" ? t.success : t.ink2
    signal menuRequested(var item)
    height: 22; radius: 11; width: compact ? 22 : r.implicitWidth + 18
    color: Qt.alpha(tone, ma.pressed ? .26 : hh.hovered && interactive ? .20 : status === "todo" ? .08 : .13)
    Behavior on color { ColorAnimation { duration: t.fast } }
    Row {
        id: r; anchors.centerIn: parent; spacing: 5
        UiIcon { name: cs.icons[cs.status] || "circle"; size: 12; color: cs.tone; anchors.verticalCenter: parent.verticalCenter }
        Text { visible: !cs.compact; text: cs.names[cs.status] || ""; color: cs.tone; font.family: t.sans; font.pixelSize: t.fsMicro; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
    }
    HoverHandler { id: hh; cursorShape: cs.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor }
    MouseArea { id: ma; anchors.fill: parent; anchors.margins: -3; enabled: cs.interactive; onClicked: cs.menuRequested(cs) }
}
