// Clients: small modal sheet (dim + card). Put the fields inside; primary button emits accepted().
import QtQuick
import QtQuick.Effects

FocusScope {
    id: dl
    property bool open: false
    property string title: ""
    property string icon: "pencil"
    property string hint: "↵ saves · Esc cancels"
    property string okText: "Save"
    property bool okEnabled: true
    property int boxW: 520
    default property alias content: slot.data
    signal accepted()
    function close() { open = false }
    parent: win.contentItem                              // cover the whole window, not just the tab
    Connections { target: win; function onViewChanged() { dl.open = false } }
    visible: opacity > 0
    opacity: open ? 1 : 0
    z: 30
    Behavior on opacity { NumberAnimation { duration: t.med; easing.type: Easing.OutQuart } }
    Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && dl.open) e.accepted = true }
    Keys.onEscapePressed: close()
    Rectangle { anchors.fill: parent; color: Qt.alpha(t.bg, .66); radius: t.r4 }
    MouseArea { anchors.fill: parent; enabled: dl.open; hoverEnabled: dl.open; onClicked: dl.close() }
    Item {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: dl.open ? -10 : -4
        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
        width: Math.min(dl.boxW, dl.width - 48); height: col.implicitHeight + 44
        RectangularShadow { anchors.fill: bg; radius: bg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
        Rectangle { id: bg; anchors.fill: parent; radius: t.r3; color: t.overlay; border.width: 1; border.color: t.lineStrong }
        MouseArea { anchors.fill: parent }
        Column {
            id: col
            x: 24; y: 22; width: parent.width - 48; spacing: 16
            Row {
                spacing: 10
                UiIcon { name: dl.icon; size: 16; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                Text { text: dl.title; color: t.ink; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold }
            }
            Column { id: slot; width: parent.width; spacing: 12 }
            Item {
                width: parent.width; height: 32
                Text { anchors.verticalCenter: parent.verticalCenter; text: dl.hint; color: t.ink3; font.pixelSize: t.fsSmall }
                Row {
                    anchors.right: parent.right; spacing: 8
                    UiButton { text: "Cancel"; variant: "ghost"; onClicked: dl.close() }
                    UiButton { text: dl.okText; icon: "check"; variant: "primary"; enabled: dl.okEnabled; onClicked: dl.accepted() }
                }
            }
        }
    }
}
