// Small round icon button for the ME tab. confirm: first click arms (red), the second click fires.
import QtQuick
import QtQuick.Controls.Basic

Rectangle {
    id: ib
    property int glyph: 0
    property string tip: ""
    property bool lit: false
    property color litColor: c.cyan
    property bool danger: false
    property bool confirm: false
    property bool armed: false
    property int size: 28
    readonly property bool hot: ib_hh.hovered
    signal clicked()
    width: size; height: size; radius: size / 2
    color: armed ? Qt.rgba(1, 0.3, 0.43, ibMa.pressed ? 0.34 : 0.22)
         : ibMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.26)
         : hot ? (danger ? Qt.rgba(1, 0.3, 0.43, 0.13) : Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.14))
         : lit ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.10) : "transparent"
    border.width: armed ? 1 : 0
    border.color: Qt.rgba(1, 0.3, 0.43, 0.6)
    scale: ibMa.pressed ? 0.93 : 1
    Behavior on color { ColorAnimation { duration: 70 } }
    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
    Text {
        anchors.centerIn: parent
        text: String.fromCodePoint(ib.glyph)
        font.family: c.mono; font.pixelSize: Math.round(ib.size * 0.52)
        color: ib.armed || (ib.danger && ib.hot) ? c.red : ib.lit ? ib.litColor : ib.hot ? c.cyan : c.soft
        Behavior on color { ColorAnimation { duration: 70 } }
    }
    Timer { id: disarm; interval: 3000; onTriggered: ib.armed = false }
    HoverHandler { id: ib_hh }
    MouseArea {
        id: ibMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (ib.confirm && !ib.armed) { ib.armed = true; disarm.restart(); return }
            ib.armed = false; ib.clicked()
        }
    }
    ToolTip.visible: tip !== "" && hot; ToolTip.delay: 450; ToolTip.text: armed ? "click again to confirm" : tip
}
