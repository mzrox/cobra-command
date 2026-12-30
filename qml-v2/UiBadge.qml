// Small status pill. tone: neutral | accent | success | warning | danger | info
import QtQuick

Rectangle {
    id: bd
    property string text: ""
    property string icon: ""
    property string tone: "neutral"
    readonly property color base: tone === "accent" ? t.accent : tone === "success" ? t.success : tone === "warning" ? t.warning
                                : tone === "danger" ? t.danger : tone === "info" ? t.info : t.ink2
    height: 20; radius: 10
    width: r.implicitWidth + 14
    color: tone === "neutral" ? Qt.alpha(t.ink, .07) : Qt.alpha(base, .14)
    Row {
        id: r; anchors.centerIn: parent; spacing: 4
        UiIcon { visible: bd.icon !== ""; name: bd.icon; size: 12; color: bd.base; anchors.verticalCenter: parent.verticalCenter }
        Text { text: bd.text; color: bd.tone === "neutral" ? t.ink2 : bd.base; font.family: t.sans; font.pixelSize: t.fsMicro
               font.weight: Font.Medium; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
    }
}
