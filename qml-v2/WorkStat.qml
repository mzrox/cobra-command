// Inline icon + mono number (git counters in project rows).
import QtQuick

Row {
    id: ws
    property string icon: "circle"
    property string text: ""
    property color tone: t.ink2
    spacing: 3
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    UiIcon { name: ws.icon; size: 12; color: ws.tone; anchors.verticalCenter: parent.verticalCenter }
    Text { text: ws.text; color: ws.tone; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
}
