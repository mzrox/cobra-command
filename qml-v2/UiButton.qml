// Button. variant: primary | secondary | ghost | danger ; size: sm | md | lg ; confirm: second click within 3 s
import QtQuick

Rectangle {
    id: b
    property string text: ""
    property string icon: ""
    property string variant: "secondary"
    property string size: "md"
    property bool confirm: false
    property bool busy: false
    property bool armed: false
    property bool checked: false                          // for toggle-like buttons (secondary only)
    readonly property bool hovered: hh.hovered && enabled
    readonly property bool down: ma.pressed && enabled
    signal clicked()

    readonly property int h: size === "sm" ? 28 : size === "lg" ? 40 : 32
    readonly property color fill: variant === "primary" ? (down ? t.accentLo : hovered ? t.accentHi : t.accent)
                                : variant === "danger" ? (armed ? t.danger : down ? Qt.alpha(t.danger, .30) : hovered ? Qt.alpha(t.danger, .20) : Qt.alpha(t.danger, .12))
                                : variant === "ghost" ? (down ? Qt.alpha(t.ink, .10) : hovered ? Qt.alpha(t.ink, .06) : "transparent")
                                : checked ? (down ? Qt.lighter(t.raised, 1.35) : hovered ? Qt.lighter(t.raised, 1.28) : Qt.lighter(t.raised, 1.2))
                                : (down ? Qt.lighter(t.raised, 1.25) : hovered ? Qt.lighter(t.raised, 1.14) : t.raised)
    readonly property color ink: variant === "primary" ? t.onAccent : variant === "danger" ? (armed ? t.onAccent : t.danger)
                               : variant === "ghost" ? (hovered ? t.ink : t.ink2) : t.ink

    implicitHeight: h
    implicitWidth: row.implicitWidth + (text !== "" ? (size === "sm" ? 20 : 28) : 0) + (text === "" ? h - row.implicitWidth : 0)
    radius: t.r2
    color: fill
    opacity: enabled ? 1 : 0.45
    scale: down ? 0.97 : 1
    Behavior on color { ColorAnimation { duration: t.fast } }
    Behavior on scale { NumberAnimation { duration: t.fast; easing.type: Easing.OutQuart } }

    // keyboard focus ring
    Rectangle { anchors.fill: parent; anchors.margins: -3; radius: parent.radius + 3; color: "transparent"
                border.width: 2; border.color: Qt.alpha(t.accent, .55); visible: b.activeFocus }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        UiIcon { visible: b.icon !== "" && !b.busy; name: b.icon; size: b.size === "sm" ? 14 : 16; color: b.checked && b.variant === "secondary" ? t.accent : b.ink; anchors.verticalCenter: parent.verticalCenter }
        UiIcon { visible: b.busy; name: "loader-circle"; size: b.size === "sm" ? 14 : 16; color: b.ink; anchors.verticalCenter: parent.verticalCenter
                 RotationAnimator on rotation { running: b.busy && b.visible && b.Window.window !== null && b.Window.window.visible && !cfg.reduceMotion; from: 0; to: 360; duration: 900; loops: Animation.Infinite } }
        Text { visible: b.text !== ""; text: b.armed ? "Confirm?" : b.text; color: b.ink; font.family: t.sans
               font.pixelSize: b.size === "sm" ? t.fsSmall : t.fsBody; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
    }
    HoverHandler { id: hh; cursorShape: b.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    MouseArea {
        id: ma; anchors.fill: parent; enabled: b.enabled && !b.busy
        onClicked: {
            if (b.confirm && !b.armed) { b.armed = true; disarm.restart(); return }
            b.armed = false; b.clicked()
        }
    }
    Keys.onPressed: (e) => { if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { ma.clicked(null); e.accepted = true } }
    Timer { id: disarm; interval: 3000; onTriggered: b.armed = false }
}
