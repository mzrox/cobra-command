// Floating "listening…" pill for dictation. Reads the `voice` backend; shows itself only while recording/transcribing.
import QtQuick

Rectangle {
    id: vo
    property string stopHint: voice.target === "composer" ? "click the mic again to stop" : "press " + voice.hotkey + " again to stop"
    readonly property bool on: voice.state !== "idle"
    readonly property bool listening: voice.state === "listening"
    width: row.implicitWidth + 30; height: 36; radius: 18
    color: c.raised
    border.width: 1
    border.color: listening ? Qt.rgba(1, 0.3, 0.43, 0.55) : Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5)
    Behavior on border.color { ColorAnimation { duration: 70 } }
    opacity: on ? 1 : 0
    visible: opacity > 0
    scale: on ? 1 : 0.94
    Behavior on opacity { NumberAnimation { duration: 140 } }
    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 10
        Rectangle {                                                    // pulsing red dot / accent spinner dot
            width: 9; height: 9; radius: 4.5; anchors.verticalCenter: parent.verticalCenter
            color: vo.listening ? c.red : c.cyan
            SequentialAnimation on opacity {
                running: vo.visible && vo.on && !cfg.reduceMotion; loops: Animation.Infinite
                NumberAnimation { to: 0.25; duration: 520; easing.type: Easing.InOutSine }
                NumberAnimation { to: 1; duration: 520; easing.type: Easing.InOutSine }
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: vo.listening ? "listening…" : "transcribing…"
            color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium
        }
        Text {
            visible: vo.listening
            anchors.verticalCenter: parent.verticalCenter
            text: vo.stopHint
            color: c.muted; font.family: c.sans; font.pixelSize: 11
        }
    }
}
