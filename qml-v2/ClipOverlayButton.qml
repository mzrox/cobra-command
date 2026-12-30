// Icon button that sits on top of an image (screenshot hover actions / preview): dark translucent backdrop.
// confirm: first click arms (danger), second fires within 3 s.
import QtQuick

Rectangle {
    id: ob
    property string icon: "circle"
    property string tip: ""
    property bool danger: false
    property bool confirm: false
    property bool armed: false
    property int box: 30
    readonly property bool hovered: hh.hovered
    signal clicked()
    width: box; height: box; radius: t.r2
    color: armed ? t.danger : ma.pressed ? Qt.alpha("black", .85) : hovered ? Qt.alpha("black", .78) : Qt.alpha("black", .58)
    border.width: 1; border.color: armed ? t.danger : hovered ? Qt.alpha(t.ink, .22) : Qt.alpha(t.ink, .10)
    scale: ma.pressed ? 0.94 : 1
    Behavior on color { ColorAnimation { duration: t.fast } }
    Behavior on scale { NumberAnimation { duration: t.fast; easing.type: Easing.OutQuart } }
    UiIcon { anchors.centerIn: parent; name: ob.armed ? "check" : ob.icon; size: Math.round(ob.box * 0.5)
             color: ob.armed ? t.onAccent : ob.danger && ob.hovered ? t.danger : ob.hovered ? t.ink : t.ink2 }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    MouseArea {
        id: ma; anchors.fill: parent
        onClicked: { if (ob.confirm && !ob.armed) { ob.armed = true; dis.restart(); return } ob.armed = false; ob.clicked() }
    }
    Timer { id: dis; interval: 3000; onTriggered: ob.armed = false }
    UiTooltip { target: ob; text: ob.armed ? "Click again to confirm" : ob.tip; shown: ob.hovered && ob.tip !== "" }
}
