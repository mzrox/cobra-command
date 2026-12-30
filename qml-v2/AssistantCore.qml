// The assistant's "core": a tick ring around a diamond with a signal dot. Static when idle; while thinking (live) the ring
// sweeps and the diamond counter-turns — GPU animators only (no repaints). `waiting` = needs you (warning tone).
import QtQuick
import QtQuick.Effects

Item {
    id: core
    property real size: 40
    property bool live: false                              // thinking / working
    property bool waiting: false                           // waiting for an approval
    property bool canAnimate: true                         // caller: page active && visible
    readonly property bool hot: live || waiting
    readonly property bool anim: live && !waiting && canAnimate && visible && !cfg.reduceMotion
    readonly property color tone: waiting ? t.warning : t.accent
    readonly property int n: size >= 56 ? 48 : size >= 30 ? 32 : 16
    readonly property real tickLen: Math.max(2, Math.round(size * 0.09))
    width: size; height: size

    // soft halo while live
    Rectangle {
        anchors.centerIn: parent
        width: core.size * 0.86; height: width; radius: width / 2
        color: Qt.alpha(core.tone, core.hot ? .10 : 0)
        Behavior on color { ColorAnimation { duration: t.med } }
    }

    // tick ring
    Item {
        id: ring
        anchors.fill: parent
        Repeater {
            model: core.n
            Item {
                required property int index
                readonly property bool major: index % (core.n / 4) === 0
                readonly property real k: index / core.n
                anchors.fill: parent
                rotation: k * 360
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 0.5
                    width: parent.major ? 1.6 : 1
                    height: parent.major ? core.tickLen * 1.5 : core.tickLen
                    antialiasing: true
                    color: core.hot ? (parent.k < 0.34 ? Qt.alpha(core.tone, 1 - parent.k * 2.4) : Qt.alpha(t.ink, parent.major ? .30 : .12))
                                    : (parent.major ? Qt.alpha(core.tone, .85) : Qt.alpha(t.ink, .18))
                }
            }
        }
        RotationAnimator on rotation { running: core.anim; from: 0; to: 360; duration: 2600; loops: Animation.Infinite }
    }

    // diamond (outer + inner hairline)
    Item {
        id: dia
        anchors.centerIn: parent
        width: core.size * 0.32; height: width
        Rectangle {
            anchors.fill: parent; rotation: 45; antialiasing: true
            color: "transparent"; border.width: core.size >= 30 ? 1.4 : 1.1; border.color: Qt.alpha(core.tone, .9)
        }
        Rectangle {
            anchors.centerIn: parent; width: parent.width * 0.52; height: width; rotation: 45; antialiasing: true
            color: "transparent"; border.width: 1; border.color: Qt.alpha(t.ink, .22)
            visible: core.size >= 30
        }
        RotationAnimator on rotation { running: core.anim; from: 360; to: 0; duration: 5200; loops: Animation.Infinite }
    }

    // signal dot (glows when live)
    RectangularShadow {
        anchors.fill: dot; radius: dot.radius; blur: 8
        color: Qt.alpha(core.tone, .8); visible: core.hot
    }
    Rectangle {
        id: dot
        anchors.centerIn: parent
        width: Math.max(3, Math.round(core.size * 0.08)); height: width; radius: width / 2
        color: core.hot ? core.tone : Qt.alpha(core.tone, .85)
    }
    onAnimChanged: if (!anim) { ring.rotation = 0; dia.rotation = 0 }
}
