// Bottom-centre toast. show(text): "!" prefix = error tone.
import QtQuick
import QtQuick.Effects

Item {
    id: to
    property string text: ""
    readonly property bool bad: text.startsWith("!")
    width: chip.width; height: chip.height
    opacity: text !== "" ? 1 : 0
    visible: opacity > 0
    y: text !== "" ? 0 : 8
    Behavior on opacity { NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
    Behavior on y { NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
    function show(s) { text = (s || "").toString(); hide.restart() }
    Timer { id: hide; interval: 2800; onTriggered: to.text = "" }
    RectangularShadow { anchors.fill: chip; radius: chip.radius; blur: 28; offset.y: 10; color: Qt.alpha("black", .45) }
    Rectangle {
        id: chip
        width: Math.min(560, r.implicitWidth + 28); height: 38; radius: 19
        color: t.overlay; border.width: 1; border.color: t.lineStrong
        Row {
            id: r; anchors.centerIn: parent; spacing: 8
            UiIcon { name: to.bad ? "circle-alert" : "check"; size: 15; color: to.bad ? t.danger : t.accent; anchors.verticalCenter: parent.verticalCenter }
            Text { text: to.text.replace(/^!\s*/, "").replace(/^[✓⧉◷🔒🧠✎…]\s*/u, ""); color: t.ink; elide: Text.ElideRight
                   width: Math.min(implicitWidth, 500); font.family: t.sans; font.pixelSize: t.fsBody; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
