// Clients: labelled multi-line field that grows with its text and autosaves (700 ms after typing, on blur, on destroy).
import QtQuick
import QtQuick.Controls.Basic as C

Column {
    id: ct
    property string label: ""
    property string placeholder: ""
    property alias text: ta.text
    property alias area: ta
    property int minH: 64
    property bool dirty: false
    default property alias extra: lr.data
    signal save(string text)
    function flush() { if (dirty) { dirty = false; tm.stop(); save(ta.text) } }
    function load(s) { tm.stop(); ta.text = s; dirty = false }
    spacing: 6
    Component.onDestruction: flush()
    Connections { target: win; function onFlushRequested() { ct.flush() } }
    Timer { id: tm; interval: 700; onTriggered: ct.flush() }
    Item {
        width: parent.width; height: Math.max(18, lr.height)
        Text { text: ct.label; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
        Row { id: lr; anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 4 }
    }
    Rectangle {
        width: parent.width; height: Math.max(ct.minH, ta.implicitHeight); radius: t.r3
        color: ta.activeFocus ? Qt.lighter(t.raised, 1.06) : hh.hovered ? Qt.alpha(t.ink, .05) : Qt.alpha(t.ink, .03)
        border.width: 1; border.color: ta.activeFocus ? Qt.alpha(t.accent, .55) : t.line
        Behavior on border.color { ColorAnimation { duration: t.fast } }
        HoverHandler { id: hh }
        C.TextArea {
            id: ta
            width: parent.width; height: parent.height
            background: null; wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText
            color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody
            placeholderText: ct.placeholder; placeholderTextColor: t.ink3
            selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
            leftPadding: 12; rightPadding: 12; topPadding: 9; bottomPadding: 9
            onTextChanged: if (activeFocus) { ct.dirty = true; tm.restart() }
            onActiveFocusChanged: if (!activeFocus) ct.flush()
        }
    }
}
