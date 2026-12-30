// System page instrument panel: faint fill, hairline border, corner brackets (accent when live or selected).
// Optional label row (label left, mono micro meta right). Content goes in the default slot, below the label.
import QtQuick

Rectangle {
    id: p
    property string label: ""
    property string meta: ""
    property string icon: ""
    property bool live: false
    property bool selected: false
    property bool flash: false                             // brief accent flash (e.g. opened from the launcher)
    property int pad: 14
    property bool clickable: false
    readonly property bool hovered: hh.hovered
    readonly property alias body: slot
    default property alias content: slot.data
    signal clicked()
    radius: t.r3
    color: selected ? Qt.alpha(t.accent, ma.pressed ? .10 : .07)
         : live || flash ? Qt.alpha(t.accent, .045)
         : clickable && ma.pressed ? Qt.alpha(t.ink, .06) : clickable && hh.hovered ? Qt.alpha(t.ink, .045) : Qt.alpha(t.ink, .025)
    border.width: 1
    border.color: selected || flash ? Qt.alpha(t.accent, .45) : live ? Qt.alpha(t.accent, .28) : t.line
    Behavior on color { ColorAnimation { duration: t.med } }
    Behavior on border.color { ColorAnimation { duration: t.med } }
    UiBrackets { tone: p.selected || p.live || p.flash ? Qt.alpha(t.accent, .75) : Qt.alpha(t.ink, .18); inset: 5; len: 8 }

    Item {
        id: head
        visible: p.label !== ""
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: p.pad; rightMargin: p.pad; topMargin: p.pad - 2 }
        height: visible ? 18 : 0
        Row {
            id: lab
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            spacing: 6
            UiIcon { visible: p.icon !== ""; name: p.icon || "circle"; size: 13; color: p.selected ? t.accent : t.ink3; anchors.verticalCenter: parent.verticalCenter }
            Text { text: p.label; color: p.selected ? t.ink : t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        }
        Text {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: Math.min(implicitWidth, head.width - lab.width - 8); elide: Text.ElideRight; horizontalAlignment: Text.AlignRight
            visible: width >= 24
            text: p.meta; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 }
        }
    }
    Item {
        id: slot
        anchors { left: parent.left; right: parent.right; top: head.visible ? head.bottom : parent.top; bottom: parent.bottom
                  leftMargin: p.pad; rightMargin: p.pad; topMargin: head.visible ? 8 : p.pad; bottomMargin: p.pad - 2 }
    }
    HoverHandler { id: hh; enabled: p.clickable; cursorShape: Qt.PointingHandCursor }
    MouseArea { id: ma; anchors.fill: parent; z: -1; enabled: p.clickable; onClicked: p.clicked() }
}
