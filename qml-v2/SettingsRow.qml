// Settings row: label + description on the left, the control on the right (default slot). Hairline rule on top.
// When the control is too wide for the column it drops under the text (stacked). pending → "Restart to apply" tag.
import QtQuick

Item {
    id: r
    property string title: ""
    property string desc: ""
    property color descColor: t.ink3
    property bool pending: false
    property string note: ""                                 // a status line under the description (icon + text)
    property string noteTone: "warning"                      // warning | danger | success
    property bool rule: true
    default property alias control: ctl.data
    readonly property bool stacked: ctl.implicitWidth > width * 0.52
    width: parent ? parent.width : 400
    implicitHeight: stacked ? txt.implicitHeight + 10 + ctl.implicitHeight + 30 : Math.max(txt.implicitHeight, ctl.implicitHeight) + 30

    Rectangle { visible: r.rule; width: parent.width; height: 1; color: t.line }
    Column {
        id: txt
        x: 0; width: r.stacked ? r.width : r.width - ctl.implicitWidth - 28
        y: r.stacked ? 15 : Math.round((r.height - implicitHeight) / 2)
        spacing: 4
        Row {
            spacing: 8
            Text { text: r.title; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
            UiBadge { visible: r.pending; text: "Restart to apply"; icon: "rotate-cw"; tone: "accent"; anchors.verticalCenter: parent.verticalCenter }
        }
        Text { visible: r.desc !== ""; width: parent.width; text: r.desc; color: r.descColor; font.pixelSize: t.fsSmall
               wrapMode: Text.Wrap; lineHeight: 1.25 }
        Row {
            visible: r.note !== ""; width: parent.width; spacing: 6; topPadding: 2
            readonly property color tone: r.noteTone === "danger" ? t.danger : r.noteTone === "success" ? t.success : t.warning
            UiIcon { name: r.noteTone === "success" ? "check" : r.noteTone === "danger" ? "circle-alert" : "triangle-alert"; size: 13; color: parent.tone; y: 3 }
            Text { width: parent.width - 19; text: r.note; color: parent.tone; font.pixelSize: t.fsSmall; wrapMode: Text.Wrap; lineHeight: 1.25 }
        }
    }
    Row {
        id: ctl
        x: r.stacked ? 0 : r.width - implicitWidth
        y: r.stacked ? txt.y + txt.implicitHeight + 10 : Math.round((r.height - implicitHeight) / 2)
        spacing: 6
    }
}
