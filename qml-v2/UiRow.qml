// List row. Leading icon (or custom `lead` item), title, subtitle, trailing meta text; `actions` (default slot) fade in on hover.
// selected → accent tint + leading dot.  dense → 36 px.  Click: clicked(mouse) ; right-click: rightClicked()
import QtQuick

Rectangle {
    id: row
    property string icon: ""
    property color iconColor: selected ? t.accent : t.ink3
    property string title: ""
    property string subtitle: ""
    property string meta: ""
    property bool selected: false
    property bool dense: false
    property bool mono: false
    property bool alwaysShowActions: false
    property alias lead: leadSlot.data
    default property alias actions: act.data
    readonly property bool hovered: hh.hovered
    signal clicked(var mouse)
    signal rightClicked()
    signal doubleClicked()
    implicitHeight: dense ? 36 : (subtitle !== "" ? 48 : 40)
    radius: t.r2
    color: selected ? Qt.alpha(t.accent, ma.pressed ? .20 : .13) : ma.pressed ? Qt.alpha(t.ink, .08) : hovered ? Qt.alpha(t.ink, .045) : "transparent"
    Behavior on color { ColorAnimation { duration: t.fast } }

    Rectangle { visible: row.selected; width: 10; height: 10; radius: 5; color: Qt.alpha(t.accent, .25)
                anchors { left: parent.left; leftMargin: 0; verticalCenter: parent.verticalCenter } }
    Rectangle { visible: row.selected; width: 4; height: 4; radius: 2; color: t.accent
                anchors { left: parent.left; leftMargin: 3; verticalCenter: parent.verticalCenter } }
    Item {
        id: leadSlot
        width: row.icon !== "" || children.length > 1 ? 20 : 0; height: 20
        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
        UiIcon { anchors.centerIn: parent; visible: row.icon !== ""; name: row.icon || "circle"; size: 16; color: row.iconColor }
    }
    Column {
        anchors { left: leadSlot.right; leftMargin: leadSlot.width > 0 ? 12 : 0; right: trail.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
        spacing: 2
        Text { width: parent.width; text: row.title; color: t.ink; elide: Text.ElideRight
               font.family: row.mono ? t.mono : t.sans; font.pixelSize: t.fsBody; font.weight: Font.Medium }
        Text { width: parent.width; visible: row.subtitle !== ""; text: row.subtitle; color: t.ink3; elide: Text.ElideRight
               font.family: t.sans; font.pixelSize: t.fsSmall }
    }
    Row {
        id: trail
        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
        spacing: 6
        Text { visible: row.meta !== ""; text: row.meta; color: row.selected ? t.ink2 : t.ink3; font.family: t.sans
               font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter
               opacity: act.children.length && (row.hovered || row.alwaysShowActions) ? 0 : 1 }
        Row {
            id: act; spacing: 2; anchors.verticalCenter: parent.verticalCenter
            opacity: row.hovered || row.alwaysShowActions || row.selected ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: t.fast } }
        }
    }
    HoverHandler { id: hh }
    MouseArea {
        id: ma; anchors.fill: parent; z: -1
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (m) => { if (m.button === Qt.RightButton) row.rightClicked(); else row.clicked(m) }
        onDoubleClicked: row.doubleClicked()
    }
}
