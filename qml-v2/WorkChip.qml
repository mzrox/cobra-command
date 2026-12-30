// Tiny mono chip for stack names, kinds and counts (Work/Clipboard). tone = text colour.
import QtQuick

Rectangle {
    id: ch
    property string text: ""
    property string icon: ""
    property color tone: t.ink2
    height: 18; radius: t.r1
    width: r.implicitWidth + 12
    color: Qt.alpha(t.ink, .06)
    Row {
        id: r; anchors.centerIn: parent; spacing: 4
        UiIcon { visible: ch.icon !== ""; name: ch.icon || "circle"; size: 11; color: ch.tone; anchors.verticalCenter: parent.verticalCenter }
        Text { text: ch.text; color: ch.tone; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 }
               anchors.verticalCenter: parent.verticalCenter }
    }
}
