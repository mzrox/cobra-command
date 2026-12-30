// Clients: the person a job is given to: initials, and the name when there is room (`full`).
import QtQuick

Row {
    id: fc
    property string name: ""
    property bool full: false
    property int size: 20
    readonly property string mono: { const w = name.split(" ").filter(x => x); return w.length ? (w[0][0] + (w.length > 1 ? w[w.length - 1][0] : "")).toUpperCase() : "" }
    spacing: 6
    Rectangle { width: fc.size; height: fc.size; radius: fc.size / 2; color: Qt.alpha(t.ink, .12); anchors.verticalCenter: parent.verticalCenter
                Text { anchors.centerIn: parent; text: fc.mono; color: t.ink2; font.pixelSize: t.fsMicro - 1; font.weight: Font.DemiBold } }
    Text { visible: fc.full; text: fc.name; color: t.ink2; font.pixelSize: t.fsSmall; width: Math.min(implicitWidth, 110); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
}
