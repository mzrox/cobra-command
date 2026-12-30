// Dictation pill: live while listening/transcribing (hidden otherwise; zero cost when idle).
import QtQuick
import QtQuick.Effects

Item {
    id: vo
    readonly property bool live: voice.state !== "idle"
    width: pill.width; height: pill.height
    opacity: live ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: t.med } }
    RectangularShadow { anchors.fill: pill; radius: pill.radius; blur: 28; offset.y: 10; color: Qt.alpha("black", .45) }
    Rectangle {
        id: pill
        width: r.implicitWidth + 32; height: 40; radius: 20
        color: t.overlay; border.width: 1; border.color: Qt.alpha(t.accent, .45)
        Row {
            id: r; anchors.centerIn: parent; spacing: 10
            Rectangle {
                width: 10; height: 10; radius: 5; color: t.accent; anchors.verticalCenter: parent.verticalCenter
                SequentialAnimation on opacity {
                    running: vo.live && vo.visible && !cfg.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { to: 0.35; duration: 600 } NumberAnimation { to: 1; duration: 600 }
                }
            }
            Text { text: voice.state === "listening" ? "Listening — press again to stop" : "Transcribing…"
                   color: t.ink; font.pixelSize: t.fsBody; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
