// Header pill: icon + label (+ optional mono value), hover/pressed/focus states, tooltip. tone: neutral | warning | accent
import QtQuick

Rectangle {
    id: p
    property string icon: ""
    property string text: ""
    property string value: ""                              // mono part, e.g. model name
    property string tip: ""
    property string tone: "neutral"
    property bool chevron: false
    property int maxValue: 150
    readonly property bool hovered: hh.hovered && enabled
    readonly property bool down: ma.pressed && enabled
    readonly property color base: tone === "warning" ? t.warning : tone === "accent" ? t.accent : t.ink2
    signal clicked()
    activeFocusOnTab: true
    implicitHeight: 30
    implicitWidth: r.implicitWidth + 22
    radius: t.r2
    color: tone !== "neutral" ? Qt.alpha(base, down ? .22 : hovered ? .17 : .11)
         : down ? Qt.alpha(t.ink, .10) : hovered ? Qt.alpha(t.ink, .07) : Qt.alpha(t.ink, .035)
    border.width: 1
    border.color: tone !== "neutral" ? Qt.alpha(base, .30) : t.line
    scale: down ? 0.97 : 1
    Behavior on color { ColorAnimation { duration: t.fast } }
    Behavior on scale { NumberAnimation { duration: t.fast; easing.type: Easing.OutQuart } }
    Rectangle { anchors.fill: parent; anchors.margins: -3; radius: parent.radius + 3; color: "transparent"
                border.width: 2; border.color: Qt.alpha(t.accent, .55); visible: p.activeFocus }
    Row {
        id: r
        anchors.centerIn: parent
        spacing: 6
        UiIcon { visible: p.icon !== ""; name: p.icon; size: 14; color: p.tone !== "neutral" ? p.base : p.hovered ? t.ink : t.ink2
                 anchors.verticalCenter: parent.verticalCenter }
        Text { visible: p.text !== ""; text: p.text; color: p.tone !== "neutral" ? p.base : p.hovered ? t.ink : t.ink2
               font.family: t.sans; font.pixelSize: t.fsSmall; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
        Text { visible: p.value !== ""; text: p.value; color: p.hovered ? t.ink : t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall
               anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; width: Math.min(implicitWidth, p.maxValue) }
        UiIcon { visible: p.chevron; name: "chevron-down"; size: 13; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
    }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    MouseArea { id: ma; anchors.fill: parent; onClicked: p.clicked() }
    Keys.onPressed: (e) => { if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { p.clicked(); e.accepted = true } }
    UiTooltip { target: p; text: p.tip; shown: p.hovered && p.tip !== "" }
}
