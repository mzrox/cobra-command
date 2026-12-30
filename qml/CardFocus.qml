// Home card: focus timer (focus.py via ctx pomo).
import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    // state is re-read on change; the 1 s tick only runs while a block is on screen
    property var fs: JSON.parse(pomo.state())
    property real now: Date.now()
    readonly property bool ticking: fs.running && !!home && home.shown && visible
    Connections { target: pomo; function onChanged() { card.fs = JSON.parse(pomo.state()); card.now = Date.now() } }
    Connections { target: card.home; function onShownChanged() { if (card.home.shown) { card.fs = JSON.parse(pomo.state()); card.now = Date.now() } } }
    Timer { interval: 1000; repeat: true; running: card.ticking; onTriggered: card.now = Date.now() }
    label: "FOCUS"; glyph: home.g(0xF051B)
    action: card.fs.running ? "STOP" : ""
    actionTip: "end this block (minutes so far still count)"
    onActionClicked: pomo.stop()
    Item {                                               // idle: pick a length
        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
        visible: !card.fs.running
        Row {
            id: fpills
            spacing: 8
            anchors.top: parent.top; anchors.topMargin: 2
            Repeater {
                model: [25, 50, 90]
                Rectangle {
                    required property int modelData
                    width: 64; height: 36; radius: 10
                    color: fpm.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.26) : fpm_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.14) : Qt.rgba(1, 1, 1, 0.03)
                    border.width: 1; border.color: fpm_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : c.line
                    scale: fpm.pressed ? 0.95 : 1
                    Behavior on color { ColorAnimation { duration: 70 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                    Text { anchors.centerIn: parent; text: parent.modelData + "m"; color: fpm_hh.hovered ? c.cyan : c.ice
                           font.family: c.mono; font.pixelSize: 14; font.bold: true }
                    HoverHandler { id: fpm_hh }
                    MouseArea { id: fpm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: pomo.start(parent.modelData, "Focus") }
                    ToolTip.visible: fpm_hh.hovered; ToolTip.delay: 600
                    ToolTip.text: "focus " + modelData + " min · Do Not Disturb on until it ends"
                }
            }
        }
        Text {
            anchors { top: fpills.bottom; topMargin: 12; left: parent.left; right: parent.right }
            elide: Text.ElideRight; color: c.muted; font.family: c.sans; font.pixelSize: 12
            text: card.fs.todayMin > 0 ? "today  " + home.hm(card.fs.todayMin) + " · " + card.fs.todayBlocks + (card.fs.todayBlocks === 1 ? " block" : " blocks")
                                         + "   ·   week  " + home.hm(card.fs.weekMin)
                                       : "pick a length · notifications pause until it ends"
        }
    }
    Item {                                               // running: countdown
        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
        visible: card.fs.running
        readonly property real remain: card.fs.ends - card.now
        Text { id: fcount; anchors { left: parent.left; top: parent.top } text: home.mmss(parent.remain)
               color: c.ice; font.family: c.mono; font.pixelSize: 34; font.bold: true }
        Column {
            anchors { left: fcount.right; leftMargin: 14; verticalCenter: fcount.verticalCenter }
            spacing: 2
            Text { text: card.fs.label || "Focus"; color: c.cyan; font.family: c.sans; font.pixelSize: 13; font.weight: Font.DemiBold }
            Text { text: "do not disturb · " + card.fs.minutes + " min"; color: c.muted; font.family: c.sans; font.pixelSize: 11 }
        }
        Btn { anchors { right: parent.right; verticalCenter: fcount.verticalCenter } width: 52; fontSize: 11; text: "+5"
              onClicked: pomo.extend(5) }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
            height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.06)
            Rectangle { height: 4; radius: 2; color: c.cyan
                        width: parent.width * Math.min(1, Math.max(0, 1 - parent.parent.remain / Math.max(1, card.fs.minutes * 60000))) }
        }
    }
}
