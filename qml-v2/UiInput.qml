// Text input: raised fill, r3, focus ring. Optional leading icon and trailing clear button.
import QtQuick
import QtQuick.Controls.Basic as C

Rectangle {
    id: f
    property alias text: field.text
    property alias input: field
    property string placeholder: ""
    property string icon: ""
    property bool clearable: true
    property int h: 36
    signal accepted()
    property bool sideKeys: false                        // while empty, ← → are passed on (to move in a grid below)
    signal sideKey(int d)
    implicitHeight: h; implicitWidth: 240
    radius: t.r3
    color: field.activeFocus ? Qt.lighter(t.raised, 1.06) : hh.hovered ? Qt.lighter(t.raised, 1.04) : t.raised
    border.width: 1
    border.color: field.activeFocus ? Qt.alpha(t.accent, .55) : t.line
    Behavior on border.color { ColorAnimation { duration: t.fast } }
    HoverHandler { id: hh; cursorShape: Qt.IBeamCursor }
    UiIcon { id: ic; visible: f.icon !== ""; name: f.icon; size: 15; color: field.activeFocus ? t.ink2 : t.ink3
             anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter } }
    C.TextField {
        id: field
        anchors { left: ic.visible ? ic.right : parent.left; leftMargin: ic.visible ? 8 : 12
                  right: clr.visible ? clr.left : parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
        background: null; padding: 0
        color: t.ink; placeholderText: f.placeholder; placeholderTextColor: t.ink3
        font.family: t.sans; font.pixelSize: t.fsBody
        selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
        onAccepted: f.accepted()
        Keys.onPressed: (e) => { if (f.sideKeys && text === "" && (e.key === Qt.Key_Left || e.key === Qt.Key_Right)) { e.accepted = true; f.sideKey(e.key === Qt.Key_Left ? -1 : 1) } }
    }
    UiIconButton { id: clr; visible: f.clearable && field.text !== ""; icon: "x"; box: 24; iconSize: 14
                   anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                   onClicked: { field.text = ""; field.forceActiveFocus() } }
    function focusInput() { field.forceActiveFocus() }
}
