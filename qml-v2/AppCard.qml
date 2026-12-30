// Apps: one app with its open windows. Row: click = go to it · pin = stick on top · right-click = everything else.
import QtQuick

Rectangle {
    id: cd
    property var pg
    property var s: null                                 // {key, app, wins, more}
    readonly property var app: s ? s.app : ({name: "", icon: "", mem: "", wins: []})
    readonly property string ids: s ? s.wins.map(w => w.id).join(",") : ""      // rows are rebuilt only when windows come or go, not when a title changes
    radius: t.r3; color: hh.hovered ? Qt.alpha(t.ink, .04) : Qt.alpha(t.ink, .028); border.width: 1; border.color: hh.hovered ? t.lineStrong : t.line
    Behavior on color { ColorAnimation { duration: t.fast } }
    Behavior on border.color { ColorAnimation { duration: t.fast } }
    HoverHandler { id: hh }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.RightButton; onClicked: cd.pg.appMenu(cd.s.key, mb) }

    Image { id: ic; x: 15; y: 14; width: 38; height: 38; sourceSize: Qt.size(76, 76); source: cd.app.icon ? "image://icon/" + cd.app.icon : "" }
    Column {
        anchors { left: ic.right; leftMargin: 13; right: mb.left; rightMargin: 8; verticalCenter: ic.verticalCenter } spacing: 4
        Text { width: parent.width; text: cd.app.name; color: t.ink; font.pixelSize: t.fsHeading + 1; font.weight: Font.DemiBold; elide: Text.ElideRight; textFormat: Text.PlainText }
        Text { width: parent.width; visible: text !== ""; text: [cd.app.wins.length > 1 ? cd.app.wins.length + " windows" : "", cd.app.mem ? cd.app.mem + " memory" : ""].filter(x => x).join("  ·  ")
               color: t.ink3; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; elide: Text.ElideRight }
    }
    UiIconButton { id: mb; anchors { right: parent.right; rightMargin: 8; verticalCenter: ic.verticalCenter } icon: "ellipsis"; tip: "More"; opacity: hh.hovered ? 1 : 0; enabled: hh.hovered; onClicked: cd.pg.appMenu(cd.s.key, mb)
                   Behavior on opacity { NumberAnimation { duration: t.fast } } }
    Column {
        x: 6; y: 66; width: parent.width - 12
        Repeater {
            model: cd.ids === "" ? [] : cd.ids.split(",")
            Rectangle {
                id: row
                required property string modelData
                readonly property var w: (cd.pg.winOf[modelData] || {w: {title: "", desk: 0}}).w
                readonly property bool cur: cd.pg.target === modelData
                readonly property bool hot: rh.hovered
                width: parent.width; height: 36; radius: t.r2
                color: ma.pressed ? Qt.alpha(t.ink, .09) : cur ? Qt.alpha(t.accent, .12) : hot ? Qt.alpha(t.ink, .055) : "transparent"
                Behavior on color { ColorAnimation { duration: t.fast } }
                onCurChanged: if (cur && cd.pg.hl !== "") cd.pg.reveal(this)
                HoverHandler { id: rh; cursorShape: Qt.PointingHandCursor }
                MouseArea { id: ma; anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            onClicked: (e) => { if (e.button === Qt.RightButton) cd.pg.winMenu(row.modelData, row); else if (e.button === Qt.MiddleButton) openapps.close(row.modelData); else cd.pg.go(row.modelData) } }
                Text { anchors { left: parent.left; leftMargin: 10; right: row.hot ? acts.left : meta.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                       text: row.w.title; color: row.w.min ? t.ink3 : t.ink; font.pixelSize: t.fsBody; elide: Text.ElideRight; textFormat: Text.PlainText }
                Row {
                    id: meta; visible: !row.hot; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } spacing: 8
                    Text { visible: text !== ""; text: row.w.min ? "Minimised" : row.w.here === false && row.w.desk ? "Desktop " + row.w.desk : ""; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                    UiIcon { visible: !!row.w.top; name: "pin"; size: 14; color: t.accent; anchors.verticalCenter: parent.verticalCenter }
                }
                Row {
                    id: acts; visible: row.hot; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    UiIconButton { id: pb; icon: row.w.top ? "pin-off" : "pin"; tip: row.w.top ? "Unstick  Ctrl+P" : "Stick on top  Ctrl+P"; active: !!row.w.top; box: 28; iconSize: 15; onClicked: cd.pg.pin(row.modelData, pb) }
                    UiIconButton { icon: row.w.min ? "expand" : "minus"; tip: row.w.min ? "Restore" : "Minimise"; box: 28; iconSize: 15; onClicked: openapps.minimize(row.modelData, !row.w.min) }
                    UiIconButton { icon: "x"; tip: "Close  Ctrl+W"; box: 28; iconSize: 15; onClicked: openapps.close(row.modelData) }
                }
            }
        }
        UiButton { visible: !!cd.s && cd.s.more > 0; text: cd.s && cd.s.more ? cd.s.more + " more" : ""; icon: "chevron-down"; size: "sm"; variant: "ghost"; onClicked: cd.pg.expand(cd.s.key) }
    }
}
