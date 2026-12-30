// Planner: crisp circular check. Completing plays a short fill + drawn check mark, then emits toggled();
// un-checking emits at once. activate() is the keyboard path (Space).
import QtQuick
import QtQuick.Shapes

Item {
    id: ck
    property bool checked: false
    property bool warn: false                              // overdue ring
    property int size: 18
    property string tip: ""
    signal toggled()
    property bool _anim: false
    readonly property bool shown: checked || _anim
    readonly property bool hovered: hh.hovered
    width: size; height: size
    onCheckedChanged: { _anim = false; safety.stop() }

    function activate() {
        if (checked) { toggled(); return }
        if (_anim) return
        _anim = true; safety.restart()
        if (cfg.reduceMotion) toggled(); else fire.restart()
    }
    Timer { id: fire; interval: 230; onTriggered: ck.toggled() }
    Timer { id: safety; interval: 1800; onTriggered: ck._anim = false }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: ck.shown ? t.success : ma.pressed ? Qt.alpha(t.success, .30) : ck.hovered ? Qt.alpha(t.success, .14) : "transparent"
        border.width: 1.5
        border.color: ck.shown || ck.hovered ? t.success : ck.warn ? t.warning : t.ink4
        scale: ma.pressed ? 0.86 : (ck._anim ? 1.08 : 1)
        Behavior on color { ColorAnimation { duration: t.fast } }
        Behavior on border.color { ColorAnimation { duration: t.fast } }
        Behavior on scale { enabled: !cfg.reduceMotion; NumberAnimation { duration: t.med; easing.type: Easing.OutQuart } }
    }
    Item {                                                 // left-to-right reveal draws the check
        clip: true
        visible: width > 0.5
        height: ck.size
        width: ck.shown ? ck.size : 0
        Behavior on width { enabled: !cfg.reduceMotion; NumberAnimation { duration: 200; easing.type: Easing.OutQuart } }
        Shape {
            width: ck.size; height: ck.size
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: t.onAccent; strokeWidth: Math.max(1.6, ck.size / 10); fillColor: "transparent"
                capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                startX: ck.size * 0.29; startY: ck.size * 0.52
                PathLine { x: ck.size * 0.44; y: ck.size * 0.67 }
                PathLine { x: ck.size * 0.72; y: ck.size * 0.36 }
            }
        }
    }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    MouseArea { id: ma; anchors.fill: parent; anchors.margins: -6; onClicked: ck.activate() }
    UiTooltip { target: ck; text: ck.tip; shown: ck.hovered && ck.tip !== "" }
}
