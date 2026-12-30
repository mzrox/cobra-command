// A call is being recorded (or turned into notes): small pill on every page. Click → Planner › Calls. Hidden otherwise.
import QtQuick

Rectangle {
    id: cp
    readonly property bool live: calls.state !== "idle"
    property real now: Date.now()
    visible: live && win.view !== "organize"
    width: row.implicitWidth + 26; height: 32; radius: 16
    color: Qt.alpha(calls.state === "recording" ? t.danger : t.accent, .14)
    border.width: 1; border.color: Qt.alpha(calls.state === "recording" ? t.danger : t.accent, .45)
    Timer { interval: 1000; repeat: true; running: cp.visible && calls.state === "recording" && win.visible; onTriggered: cp.now = Date.now() }
    Row {
        id: row; anchors.centerIn: parent; spacing: 8
        Rectangle { width: 8; height: 8; radius: 4; anchors.verticalCenter: parent.verticalCenter; color: calls.state === "recording" ? t.danger : t.accent }
        Text {
            anchors.verticalCenter: parent.verticalCenter; color: t.ink; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }
            text: {
                if (calls.state !== "recording") return "Making call notes…"
                const s = Math.max(0, Math.floor((cp.now - calls.startedMs) / 1000))
                return "Recording call  " + Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
            }
        }
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    MouseArea { anchors.fill: parent; onClicked: win.go("calls:open") }
}
