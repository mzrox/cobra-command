// System → Cleanup: reclaimable space, one card per thing, each with a plain-words note and one action.
// Root actions open kitty with the exact command; user-level ones use a two-click confirm.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

Item {
    id: cc
    property bool active: false
    property var d: ({})
    property bool scanning: false
    function g(cp) { return String.fromCodePoint(cp) }
    function load(json) { const x = JSON.parse(json); scanning = !!x.scanning; if (x.items) d = x }
    onActiveChanged: if (active) { scanning = true; care.cleanupAsync(false) }
    Component.onCompleted: { const j = care.cleanupCached(); if (j !== "{}") d = JSON.parse(j) }
    Connections { target: care; function onCleanupReady(json) { cc.load(json) } }

    Item {
        id: top
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 58
        Row {
            anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
            spacing: 14
            Text { text: cc.d.totalH ? "~" + cc.d.totalH : "…"; color: c.ice; font.family: c.mono; font.pixelSize: 30; font.bold: true
                   anchors.verticalCenter: parent.verticalCenter }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text { text: "RECLAIMABLE"; color: c.soft; font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 2.5 }
                Text { text: cc.scanning ? "measuring…" : "root actions open kitty with the exact command — you approve there"
                       color: cc.scanning ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 11 }
            }
        }
        Btn { anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
              text: cc.scanning ? "measuring…" : "Rescan"; glyph: cc.g(0xF0450); onClicked: { cc.scanning = true; care.cleanupAsync(true) } }
    }

    GridView {
        id: grid
        // cards carry 7 px on each side, the grid overhangs by 7: outer edges line up with the bar above, 14 px gaps between cards
        anchors { left: parent.left; right: parent.right; top: top.bottom; bottom: parent.bottom; topMargin: 6; leftMargin: -7; rightMargin: -7 }
        clip: true
        cellWidth: Math.floor((width - (ScrollBar.vertical.visible ? 12 : 0)) / 2); cellHeight: 120
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        ScrollBar.vertical: ThinBar {}
        model: cc.d.items || []
        delegate: Item {
            id: cell
            required property var modelData
            readonly property var it: modelData
            width: grid.cellWidth; height: grid.cellHeight
            Rectangle {
                id: card
                anchors { fill: parent; leftMargin: 7; rightMargin: 7; bottomMargin: 14 }
                radius: 14
                color: hov.hovered ? c.raised : c.panel
                border.width: 1; border.color: hov.hovered ? Qt.rgba(1, 1, 1, 0.1) : c.line
                Behavior on color { ColorAnimation { duration: 70 } }
                Behavior on border.color { ColorAnimation { duration: 70 } }
                HoverHandler { id: hov }
                Rectangle {
                    id: ic
                    anchors { left: parent.left; leftMargin: 14; top: parent.top; topMargin: 14 }
                    width: 34; height: 34; radius: 10
                    color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.1)
                    Text { anchors.centerIn: parent; text: cc.g(cell.it.glyph || 0xF00E2); color: c.cyan; font.family: c.mono; font.pixelSize: 17 }
                }
                Column {
                    anchors { left: ic.right; leftMargin: 12; right: sizeT.left; rightMargin: 12; top: parent.top; topMargin: 13 }
                    spacing: 3
                    Text { width: parent.width; text: cell.it.title; color: c.ice; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 13; font.weight: Font.DemiBold }
                    Text { width: parent.width; text: cell.it.desc; color: c.muted; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                           font.family: c.sans; font.pixelSize: 11; lineHeight: 1.1 }
                }
                Text {
                    id: sizeT
                    anchors { right: parent.right; rightMargin: 16; top: parent.top; topMargin: 14 }
                    text: cell.it.sizeH; color: cell.it.size > 1073741824 ? c.amber : cell.it.size > 0 ? c.soft : c.faint
                    font.family: c.mono; font.pixelSize: 16; font.bold: true
                }
                Row {                                                 // bottom line: hint / sub-folders · action
                    anchors { left: ic.right; leftMargin: 12; right: act.left; rightMargin: 10; bottom: parent.bottom; bottomMargin: 12 }
                    spacing: 6
                    clip: true
                    Rectangle {
                        visible: !!cell.it.hint
                        height: 22; width: ht.implicitWidth + 16; radius: 11
                        color: hma_hh.hovered ? Qt.rgba(1, 0.71, 0.28, 0.18) : Qt.rgba(1, 0.71, 0.28, 0.1)
                        Behavior on color { ColorAnimation { duration: 70 } }
                        Text { id: ht; anchors.centerIn: parent; text: "⧉ " + (cell.it.hint || ""); color: c.amber; font.family: c.mono; font.pixelSize: 10 }
                        HoverHandler { id: hma_hh }
                        MouseArea { id: hma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { sys.copy(cell.it.hint); win.say("⧉  copied — paste it in a terminal") } }
                    }
                    Repeater {
                        model: (cell.it.subs || []).slice(0, 4)
                        Rectangle {
                            id: sb
                            required property var modelData
                            height: 22; width: sbt.implicitWidth + 14; radius: 11
                            color: sbm.pressed ? Qt.rgba(1, 1, 1, 0.12) : sbm_hh.hovered ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.03)
                            border.width: 1; border.color: c.line
                            scale: sbm.pressed ? 0.95 : 1
                            Behavior on color { ColorAnimation { duration: 70 } }
                            Behavior on scale { NumberAnimation { duration: 90 } }
                            Text { id: sbt; anchors.centerIn: parent; text: sb.modelData.name + " " + sb.modelData.sizeH; color: sbm_hh.hovered ? c.ice : c.soft
                                   font.family: c.mono; font.pixelSize: 10 }
                            HoverHandler { id: sbm_hh }
                            MouseArea { id: sbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: care.openPath(sb.modelData.path) }
                            ToolTip.visible: sbm_hh.hovered; ToolTip.delay: 600; ToolTip.text: "open " + sb.modelData.path
                        }
                    }
                    Text {
                        visible: cell.it.kind === "term" && !!cell.it.act && !cell.it.hint
                        anchors.verticalCenter: parent.verticalCenter
                        text: "$ " + (cell.it.cmd || ""); color: c.faint; font.family: c.mono; font.pixelSize: 10; elide: Text.ElideRight
                        width: Math.min(implicitWidth, card.width - 200)
                    }
                }
                Btn {
                    id: act
                    visible: !!cell.it.act
                    anchors { right: parent.right; rightMargin: 12; bottom: parent.bottom; bottomMargin: 10 }
                    height: 28; fontSize: 11
                    text: cell.it.act || ""
                    glyph: cell.it.kind === "term" ? cc.g(0xF018D) : cell.it.kind === "open" ? cc.g(0xF0770) : ""
                    confirm: !!cell.it.confirm; danger: !!cell.it.confirm
                    onClicked: { care.cleanAction(cell.it.id); if (cell.it.kind === "run") cc.scanning = true }
                }
                Text { visible: !cell.it.act; anchors { right: parent.right; rightMargin: 16; bottom: parent.bottom; bottomMargin: 15 }
                       text: "nothing to do ✓"; color: c.faint; font.family: c.mono; font.pixelSize: 10 }
            }
        }
        Empty { visible: grid.count === 0; text: "measuring caches, orphans, trash…\nthe first scan can take a little while" }
    }
}
