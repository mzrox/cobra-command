// Edit one locker document: title · category · expiry (+ reminder 30 days before) · tags · notes.
import QtQuick
import QtQuick.Controls.Basic

Rectangle {
    id: ed
    property var d: null
    property var cats: []
    property string cat: "other"
    visible: d !== null
    color: Qt.rgba(0.02, 0.03, 0.05, 0.72)
    function openFor(row) {
        d = row; cat = row.category
        title.text = row.title; expiry.text = row.expiry; tags.text = row.tags; notes.text = row.notes; remind.on = row.remind
        title.forceActiveFocus(); title.selectAll()
    }
    function close() { d = null }
    function save() {
        docs.update(d.id, JSON.stringify({title: title.text, category: cat, expiry: expiry.text, tags: tags.text, notes: notes.text, remind: remind.on}))
        close()
    }
    MouseArea { anchors.fill: parent; onClicked: ed.close() }          // click outside = cancel
    Keys.onEscapePressed: ed.close()

    component Field: TextField {
        height: 34
        leftPadding: 12; rightPadding: 12
        color: c.ice; font.family: c.sans; font.pixelSize: 13
        placeholderTextColor: c.faint
        selectionColor: c.cyan; selectedTextColor: "#03141a"
        background: Rectangle { radius: 9; color: c.base; border.width: 1
                                border.color: parent.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line }
        Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }
        Keys.onEscapePressed: ed.close()
        Keys.onReturnPressed: ed.save()
    }
    component Lbl: Text { color: c.muted; font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.5 }

    Rectangle {
        id: box
        anchors.centerIn: parent
        width: Math.min(560, parent.width - 40)
        height: col.implicitHeight + 40
        radius: 16
        color: c.panel
        border.width: 1; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35)
        MouseArea { anchors.fill: parent }                                  // swallow clicks inside
        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 10
            Row {
                spacing: 9
                Text { text: String.fromCodePoint(0xF03EB); color: c.cyan; font.family: c.mono; font.pixelSize: 14 }
                Text { text: "EDIT DOCUMENT"; color: c.soft; font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 2.5 }
                Text { text: ed.d ? "  " + ed.d.filename : ""; color: c.faint; font.family: c.mono; font.pixelSize: 11; elide: Text.ElideMiddle; width: 300 }
            }
            Lbl { text: "TITLE" }
            Field { id: title; width: parent.width; placeholderText: "e.g. Passport" }
            Lbl { text: "CATEGORY" }
            Flow {
                width: parent.width; spacing: 6
                Repeater {
                    model: ed.cats
                    Rectangle {
                        required property var modelData
                        readonly property bool cur: ed.cat === modelData.key
                        width: cr.implicitWidth + 22; height: 28; radius: 14
                        color: cur ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.16) : cc_hh.hovered ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(1, 1, 1, 0.02)
                        border.width: 1; border.color: cur ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : c.line
                        Behavior on color { ColorAnimation { duration: 70 } }
                        Row { id: cr; anchors.centerIn: parent; spacing: 6
                              Text { text: String.fromCodePoint(modelData.glyph); color: parent.parent.cur ? c.cyan : c.muted; font.family: c.mono; font.pixelSize: 13 }
                              Text { text: modelData.label; color: parent.parent.cur ? c.ice : c.soft; font.family: c.sans; font.pixelSize: 12 } }
                        HoverHandler { id: cc_hh }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ed.cat = parent.modelData.key }
                    }
                }
            }
            Row {
                width: parent.width; spacing: 14
                Column {
                    width: 200; spacing: 10
                    Lbl { text: "EXPIRY DATE" }
                    Field { id: expiry; width: parent.width; placeholderText: "YYYY-MM-DD  (optional)" }
                }
                Column {
                    width: parent.width - 214; spacing: 10
                    Lbl { text: "REMINDER" }
                    Row {
                        spacing: 10; height: 34
                        CareSwitch { id: remind; anchors.verticalCenter: parent.verticalCenter; onToggled: (w) => on = w }
                        Text { anchors.verticalCenter: parent.verticalCenter; width: 240; wrapMode: Text.WordWrap
                               text: "remind me 30 days before it expires"; color: remind.on ? c.soft : c.muted; font.family: c.sans; font.pixelSize: 12 }
                    }
                }
            }
            Lbl { text: "TAGS" }
            Field { id: tags; width: parent.width; placeholderText: "comma separated  ·  e.g. original, scanned, 2026" }
            Lbl { text: "NOTES" }
            Rectangle {
                width: parent.width; height: 84; radius: 9; color: c.base; border.width: 1
                border.color: notes.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                ScrollView {
                    anchors { fill: parent; margins: 2 }
                    TextArea {
                        id: notes
                        color: c.ice; font.family: c.sans; font.pixelSize: 13; wrapMode: TextArea.Wrap
                        placeholderText: "number, issuing office, where the original is kept…"; placeholderTextColor: c.faint
                        selectionColor: c.cyan; selectedTextColor: "#03141a"; background: null
                        Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }
                        Keys.onEscapePressed: ed.close()
                    }
                }
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Btn { text: "Cancel"; onClicked: ed.close() }
                Btn { text: "Save"; active: true; glyph: String.fromCodePoint(0xF012C); onClicked: ed.save() }
            }
        }
    }
}
