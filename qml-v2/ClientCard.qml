// Clients: one card. Who, their site, and the one thing that matters now: the next open job, or the last one finished.
// Click opens the page; website and ⋯ appear on hover; right-click = ⋯.
import QtQuick

Rectangle {
    id: cd
    property var pg
    property var c: ({})
    property bool current: false                         // keyboard highlight
    readonly property bool late: c.late > 0
    readonly property bool hot: hh.hovered || current
    signal clicked()
    signal menu(var item)
    readonly property string has: [[c.logins, "login"], [c.notes, "note"]].filter(x => x[0] > 0).map(x => x[0] + " " + x[1] + (x[0] > 1 ? "s" : "")).join("  ·  ")
    height: pg.mine ? 104 : 134; radius: t.r3
    color: ma.pressed ? Qt.alpha(t.ink, .075) : hot ? Qt.alpha(t.ink, .055) : Qt.alpha(t.ink, .028)
    border.width: 1; border.color: current ? Qt.alpha(t.accent, .6) : hot ? t.lineStrong : t.line
    opacity: c.group === "archived" && !hot ? .7 : 1
    Behavior on color { ColorAnimation { duration: t.fast } }
    Behavior on border.color { ColorAnimation { duration: t.fast } }
    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
    MouseArea { id: ma; anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: (e) => { if (e.button === Qt.RightButton) cd.menu(mb); else cd.clicked() } }

    Rectangle {
        id: mono; x: 16; y: 16; width: 38; height: 38; radius: t.r3
        color: cd.c.open > 0 ? Qt.alpha(t.accent, .14) : Qt.alpha(t.ink, .065)
        Text { anchors.centerIn: parent; text: cd.c.mono || ""; color: cd.c.open > 0 ? t.accent : t.ink2; font.pixelSize: t.fsBody; font.weight: Font.DemiBold }
    }
    Column {
        anchors { left: mono.right; leftMargin: 13; right: parent.right; rightMargin: cd.hot ? 16 + act.width : 16; verticalCenter: mono.verticalCenter } spacing: 4
        Text { width: parent.width; text: cd.c.name || ""; color: t.ink; font.pixelSize: t.fsHeading + 1; font.weight: Font.DemiBold; elide: Text.ElideRight }
        Text { width: parent.width; visible: text !== ""; text: nSites > 1 ? cd.c.host + "  +" + (nSites - 1) : cd.c.host && cd.c.host !== cd.c.name ? cd.c.host : ""; readonly property int nSites: cd.c.sites ? cd.c.sites.split("\n").length : 0; color: t.ink3; font.pixelSize: t.fsSmall; elide: Text.ElideRight }
    }
    Row {
        id: act; anchors { right: parent.right; rightMargin: 8 } y: 20; spacing: 0; opacity: hh.hovered ? 1 : 0; enabled: hh.hovered
        Behavior on opacity { NumberAnimation { duration: t.fast } }
        UiIconButton { id: wb; visible: !!cd.c.host; icon: "arrow-up-right"; tip: "Open website"; onClicked: cd.pg.openSite(cd.c.id, cd.pg.siteList(cd.c), wb) }
        UiIconButton { id: mb; icon: "ellipsis"; tip: "More"; onClicked: cd.menu(mb) }
    }

    // what matters now
    Row {
        x: 16; y: 72; width: parent.width - 32; spacing: 8
        UiIcon { id: si; anchors.verticalCenter: parent.verticalCenter; size: 13; visible: !!(cd.c.next || cd.c.last)
                 name: cd.c.next ? (cd.c.nextStatus === "waiting" ? "hourglass" : cd.c.nextStatus === "doing" ? "circle-dot" : "circle") : cd.c.last ? "circle-check" : "circle"
                 color: !cd.c.next ? t.ink3 : cd.c.nextTone < 0 ? t.danger : cd.c.nextStatus === "doing" ? t.accent : cd.c.nextStatus === "waiting" ? t.warning : t.ink2 }
        Text { id: st; anchors.verticalCenter: parent.verticalCenter; width: parent.width - (si.visible ? si.width + 8 : 0); elide: Text.ElideRight; textFormat: Text.PlainText
               text: cd.c.next || cd.c.last || (cd.pg.mine ? cd.has || "Empty" : ""); color: cd.c.next ? t.ink : cd.c.last ? t.ink2 : t.ink3; font.pixelSize: t.fsBody }
    }
    Item {
        x: 16; y: 102; width: parent.width - 32; height: 16; visible: !cd.pg.mine
        Text { anchors { left: parent.left; right: cts.left; rightMargin: 10; verticalCenter: parent.verticalCenter } font.pixelSize: t.fsSmall; elide: Text.ElideRight; textFormat: Text.PlainText
               text: cd.c.next ? (cd.c.nextDue || (cd.c.nextStatus === "waiting" ? "waiting on them" : cd.c.nextStatus === "doing" ? "working" : "to do")) + (cd.c.nextWho ? "  ·  " + cd.c.nextWho : "") + (cd.c.open > 1 ? "  ·  " + (cd.c.open - 1) + " more" : "")
                     : cd.c.last ? "Done " + cd.c.lastWhen : "No jobs yet"
               color: cd.c.nextTone < 0 ? t.danger : cd.c.nextTone > 0 ? t.warning : t.ink3 }
        Row {
            id: cts; anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 12
            component Count: Row {
                id: ct
                property string icon: ""
                property int n: 0
                visible: n > 0; spacing: 5
                UiIcon { name: ct.icon || "circle"; size: 12; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                Text { text: ct.n; color: t.ink3; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
            }
            Count { icon: "key-round"; n: cd.c.logins || 0 }
            Count { icon: "notebook-text"; n: cd.c.notes || 0 }
        }
    }
}
