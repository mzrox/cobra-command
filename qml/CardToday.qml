// Home card: today's tasks + next reminders.
import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    label: "TODAY"; glyph: "○"; count: home.todays.length
    action: "OPEN"; onActionClicked: win.go("organize")
    Flickable {
        id: todayFl
        anchors.fill: parent
        clip: true; contentHeight: todayCol.height
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        ScrollBar.vertical: ThinBar {}
        Column {
            id: todayCol
            width: parent.width
            spacing: 2
            Repeater {
                model: home.todays.concat(home.upcoming).slice(0, 7)
                Rectangle {
                    id: trow
                    required property var modelData
                    width: todayCol.width; height: 36; radius: 9
                    color: trma_hh.hovered || rma_hh.hovered ? c.raised : "transparent"
                    Behavior on color { ColorAnimation { duration: 70 } }
                    HoverHandler { id: trma_hh }
                    MouseArea { id: trma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    Rectangle {
                        id: ring
                        anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                        width: 17; height: 17; radius: 8.5; border.width: 1.5
                        color: rma.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35) : rma_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.12) : "transparent"
                        border.color: rma_hh.hovered ? c.cyan : trow.modelData.prio === "high" ? c.red : c.faint
                        scale: rma.pressed ? 0.85 : 1
                        Behavior on color { ColorAnimation { duration: 70 } }
                        Behavior on border.color { ColorAnimation { duration: 70 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }
                        HoverHandler { id: rma_hh }
                        MouseArea { id: rma; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: pim.toggleTask(trow.modelData.id) }
                    }
                    Text { anchors { left: ring.right; leftMargin: 12; right: wchip.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                           text: trow.modelData.title; color: c.ice; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 13 }
                    Chip { id: wchip; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                           visible: trow.modelData.when !== ""; text: trow.modelData.when
                           tint: trow.modelData.section === "overdue" ? c.red : trow.modelData.section === "today" ? c.amber : c.cyan }
                }
            }
            Item { width: 1; height: 10; visible: win.remUp.length > 0 }
            Text { visible: win.remUp.length > 0; text: "NEXT REMINDERS"; leftPadding: 8; color: c.muted
                   font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 2 }
            Repeater {
                model: win.remUp.slice(0, 3)
                Item {
                    required property var modelData
                    required property int index
                    width: todayCol.width; height: 30
                    Text { anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                           text: "◷"; color: parent.index === 0 ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 13 }
                    Text { anchors { left: parent.left; leftMargin: 34; right: rl.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                           text: parent.modelData.title; color: c.soft; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 13 }
                    Text { id: rl; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                           text: parent.modelData.left; color: parent.index === 0 ? c.cyan : c.muted; font.family: c.mono; font.pixelSize: 11 }
                }
            }
        }
        Empty { visible: home.todays.length + home.upcoming.length + win.remUp.length === 0; text: "clear day ✓\ntype  t buy milk  or  r 5pm call mum" }
    }
}
