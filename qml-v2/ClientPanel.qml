// Clients: a block on the client page. Click the title to fold it, drag the title to move it; right-click for the same by menu.
import QtQuick

Rectangle {
    id: pn
    property var home
    property string key: ""
    property string title: ""
    property string icon: ""
    property string count: ""
    property string addTip: ""
    readonly property bool folded: home.pg.ui.closed.indexOf(key) >= 0
    default property alias content: slot.data
    property alias actions: ax.data
    signal add()
    height: hd.height + (folded ? 0 : slot.height + 8); radius: t.r3
    color: Qt.alpha(t.ink, .025); border.width: 1; border.color: home.drag === key ? Qt.alpha(t.accent, .6) : t.line
    opacity: home.drag === key ? .45 : 1
    Item {
        id: hd; width: parent.width; height: 42
        HoverHandler { id: hh; cursorShape: pn.home.drag !== "" ? Qt.ClosedHandCursor : Qt.PointingHandCursor }
        MouseArea {
            anchors.fill: parent; preventStealing: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
            property point p0
            onPressed: (e) => p0 = Qt.point(e.x, e.y)
            onPositionChanged: (e) => {
                if (!(e.buttons & Qt.LeftButton)) return
                if (pn.home.drag === "" && Math.hypot(e.x - p0.x, e.y - p0.y) > 8) pn.home.startDrag(pn.key, pn.title)
                if (pn.home.drag !== "") { const q = mapToItem(pn.home, e.x, e.y); pn.home.moveDrag(q.x, q.y) }
            }
            onReleased: (e) => { if (pn.home.drag !== "") pn.home.endDrag(true); else if (e.button === Qt.RightButton) pn.home.panelMenu(pn.key, hd); else pn.home.pg.toggleClosed(pn.key) }
            onCanceled: pn.home.endDrag(false)
        }
        Row {
            x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 9
            UiIcon { name: pn.icon; size: 15; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
            Text { text: pn.title; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
            Text { visible: text !== "" && text !== "0"; text: pn.count; color: t.ink3; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
            UiIcon { name: pn.folded ? "chevron-right" : "chevron-down"; size: 13; color: t.ink3; opacity: hh.hovered || pn.folded ? 1 : 0; anchors.verticalCenter: parent.verticalCenter }
        }
        Row {
            anchors { right: parent.right; rightMargin: 7; verticalCenter: parent.verticalCenter } spacing: 0
            UiIcon { name: "grip-vertical"; size: 14; color: t.ink3; opacity: hh.hovered ? 1 : 0; anchors.verticalCenter: parent.verticalCenter; rightPadding: 6 }
            Row { id: ax; spacing: 0 }
            UiIconButton { visible: pn.addTip !== ""; icon: "plus"; tip: pn.addTip; box: 28; onClicked: pn.add() }
        }
    }
    Item { id: slot; visible: !pn.folded; x: 6; y: hd.height; width: parent.width - 12; height: children.length ? children[0].height : 0 }
}
