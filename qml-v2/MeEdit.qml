// Edit one locker document (overlay dialog): title · category · expiry + reminder · tags · notes. Esc / click outside cancels.
import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Effects

FocusScope {
    id: ed
    property var d: null
    property var cats: []
    property string cat: "other"
    readonly property bool open: d !== null
    visible: opacity > 0
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: t.med; easing.type: Easing.OutQuart } }
    function catIcon(k) {
        return ({identity: "id-card", education: "graduation-cap", work: "briefcase", finance: "landmark", health: "heart-pulse", travel: "plane", other: "archive"})[k] || "file"
    }
    function openFor(row) {
        if (!row) return
        d = row; cat = row.category
        title.text = row.title; expiry.text = row.expiry; tags.text = row.tags; notes.text = row.notes; remind = !!row.remind
        focus = true
        Qt.callLater(() => { title.focusInput(); title.input.selectAll() })
    }
    property bool remind: false
    function close() { d = null }
    function save() {
        docs.update(d.id, JSON.stringify({title: title.text, category: cat, expiry: expiry.text, tags: tags.text, notes: notes.text, remind: remind}))
        close()
    }
    Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && ed.open) e.accepted = true }
    Keys.onEscapePressed: close()

    Rectangle { anchors.fill: parent; color: Qt.alpha(t.bg, .62) }
    MouseArea { anchors.fill: parent; enabled: ed.open; onClicked: ed.close() }

    component Label: Text { color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium }

    Item {
        id: box
        anchors.centerIn: parent
        anchors.verticalCenterOffset: ed.open ? 0 : 6
        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
        width: Math.min(560, parent.width - 48); height: col.implicitHeight + 48
        RectangularShadow { anchors.fill: bg; radius: bg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
        Rectangle { id: bg; anchors.fill: parent; radius: t.r3; color: t.overlay; border.width: 1; border.color: t.lineStrong }
        MouseArea { anchors.fill: parent }                                    // swallow clicks inside
        Column {
            id: col
            x: 24; y: 24; width: parent.width - 48
            spacing: 8
            Row {
                width: parent.width; spacing: 10
                UiIcon { name: "pencil"; size: 16; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                Text { text: "Edit document"; color: t.ink; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                Text { width: parent.width - 170; text: ed.d ? ed.d.filename : ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                       elide: Text.ElideMiddle; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
            }
            Item { width: 1; height: 4 }
            Label { text: "Title" }
            UiInput { id: title; width: parent.width; placeholder: "e.g. Passport"; clearable: false; onAccepted: ed.save() }
            Item { width: 1; height: 4 }
            Label { text: "Category" }
            Flow {
                width: parent.width; spacing: 6
                Repeater {
                    model: ed.cats
                    Rectangle {
                        id: cc
                        required property var modelData
                        readonly property bool cur: ed.cat === modelData.key
                        width: ccr.implicitWidth + 22; height: 30; radius: t.r2
                        color: cur ? Qt.alpha(t.accent, .14) : cch.hovered ? Qt.alpha(t.ink, .07) : Qt.alpha(t.ink, .035)
                        Behavior on color { ColorAnimation { duration: t.fast } }
                        Row { id: ccr; anchors.centerIn: parent; spacing: 7
                              UiIcon { name: ed.catIcon(cc.modelData.key); size: 14; color: cc.cur ? t.accent : t.ink3; anchors.verticalCenter: parent.verticalCenter }
                              Text { text: cc.modelData.label; color: cc.cur ? t.ink : t.ink2; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter } }
                        HoverHandler { id: cch; cursorShape: Qt.PointingHandCursor }
                        MouseArea { anchors.fill: parent; onClicked: ed.cat = cc.modelData.key }
                    }
                }
            }
            Item { width: 1; height: 4 }
            Row {
                width: parent.width; spacing: 16
                Column {
                    width: 200; spacing: 10
                    Label { text: "Expiry date" }
                    UiInput { id: expiry; width: parent.width; placeholder: "YYYY-MM-DD (optional)"; icon: "calendar-clock"; input.font.family: t.mono; onAccepted: ed.save() }
                }
                Column {
                    width: parent.width - 216; spacing: 10
                    Label { text: "Reminder" }
                    Item {
                        width: parent.width; height: 36
                        UiToggle { id: rt; on: ed.remind; onToggled: ed.remind = !ed.remind; anchors.verticalCenter: parent.verticalCenter }
                        Text { anchors { left: rt.right; leftMargin: 10; right: parent.right; verticalCenter: parent.verticalCenter }
                               text: "Remind me 30 days before it expires"; color: ed.remind ? t.ink2 : t.ink3; font.pixelSize: t.fsSmall; wrapMode: Text.Wrap }
                    }
                }
            }
            Item { width: 1; height: 4 }
            Label { text: "Tags" }
            UiInput { id: tags; width: parent.width; placeholder: "Comma separated — e.g. original, scanned, 2026"; onAccepted: ed.save() }
            Item { width: 1; height: 4 }
            Label { text: "Notes" }
            Rectangle {
                width: parent.width; height: Math.max(44, Math.min(88, ed.height - 520)); radius: t.r3
                color: notes.activeFocus ? Qt.lighter(t.raised, 1.06) : t.raised
                border.width: 1; border.color: notes.activeFocus ? Qt.alpha(t.accent, .55) : t.line
                Behavior on border.color { ColorAnimation { duration: t.fast } }
                C.ScrollView {
                    anchors { fill: parent; margins: 2 }
                    C.TextArea {
                        id: notes
                        color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody; wrapMode: TextEdit.Wrap
                        placeholderText: "Number, issuing office, where the original is kept…"; placeholderTextColor: t.ink3
                        selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink; background: null
                        leftPadding: 10; rightPadding: 10; topPadding: 8
                    }
                }
            }
            Item { width: 1; height: 6 }
            Item {
                width: parent.width; height: 32
                Text { anchors.verticalCenter: parent.verticalCenter; text: "↵ saves · Esc cancels"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                Row {
                    anchors.right: parent.right; spacing: 8
                    UiButton { text: "Cancel"; variant: "ghost"; onClicked: ed.close() }
                    UiButton { text: "Save"; icon: "check"; variant: "primary"; onClicked: ed.save() }
                }
            }
        }
    }
}
