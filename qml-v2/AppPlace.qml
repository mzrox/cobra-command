// Apps: where a stuck window sits. A little picture of the screen: click a corner and the window goes there, small.
import QtQuick

UiPop {
    id: pl
    property var pg
    property string wid: ""
    readonly property var w: (pg.winOf[wid] || {w: {}}).w
    property string corner: ""                           // the one just picked here
    width: 248
    function openFor(id, item) { wid = id; corner = ""; openAt(item) }
    contentItem: Column {
        spacing: 12
        Text { width: parent.width; text: pl.w.top ? "Stuck on top. Put it in a corner?" : "Stick it in a corner"; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium }
        Rectangle {                                      // the screen
            width: parent.width; height: 132; radius: t.r2; color: Qt.alpha(t.ink, .04); border.width: 1; border.color: t.lineStrong
            Repeater {
                model: ["tl", "tr", "bl", "br"]
                Rectangle {
                    id: co
                    required property string modelData
                    readonly property bool cur: pl.corner === modelData
                    objectName: "corner " + modelData
                    width: 88; height: 52; radius: t.r1
                    x: modelData[1] === "l" ? 8 : parent.width - width - 8
                    y: modelData[0] === "t" ? 8 : parent.height - height - 8
                    color: cur ? Qt.alpha(t.accent, .22) : ch.hovered ? Qt.alpha(t.accent, .14) : Qt.alpha(t.ink, .05)
                    border.width: 1; border.color: cur || ch.hovered ? Qt.alpha(t.accent, .7) : t.line
                    Behavior on color { ColorAnimation { duration: t.fast } }
                    UiIcon { anchors.centerIn: parent; visible: co.cur || ch.hovered; name: "pin"; size: 14; color: t.accent }
                    HoverHandler { id: ch; cursorShape: Qt.PointingHandCursor }
                    MouseArea { anchors.fill: parent; onClicked: { pl.corner = co.modelData; openapps.stick(pl.wid, co.modelData, pl.w.top ? !!pl.w.all : true) } }
                }
            }
        }
        Item {
            visible: pl.pg.d.desks > 1 && !!pl.w.top; width: parent.width; height: 24
            Text { anchors.verticalCenter: parent.verticalCenter; text: "On every desktop"; color: t.ink2; font.pixelSize: t.fsBody }
            UiToggle { anchors { right: parent.right; verticalCenter: parent.verticalCenter } on: !!pl.w.all; onToggled: openapps.stick(pl.wid, "", !pl.w.all) }
        }
        Item {
            width: parent.width; height: 28
            UiButton { x: -4; visible: !!pl.w.top; text: "Unstick"; icon: "pin-off"; size: "sm"; variant: "ghost"; onClicked: { openapps.unstick(pl.wid); pl.close() } }
            UiButton { anchors.right: parent.right; text: "Done"; size: "sm"; variant: "primary"; onClicked: pl.close() }
        }
    }
}
