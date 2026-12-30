// One row of the Sites status board: live dot · name + host · SSL / WordPress chips · sparkline · latency · actions.
import QtQuick

Rectangle {
    id: row
    required property var model
    property Item board
    readonly property bool hot: hh.hovered
    readonly property color tone: model.state === "up" ? t.success : model.state === "slow" ? t.warning : model.state === "down" ? t.danger : t.ink4
    readonly property var hist: model.hist ? model.hist.split(",").map(Number) : []
    readonly property real histMax: Math.max(500, ...hist)
    height: 62; radius: t.r2
    color: ma.pressed ? Qt.alpha(t.ink, .08) : hot ? Qt.alpha(t.ink, .045) : "transparent"
    Behavior on color { ColorAnimation { duration: t.fast } }
    HoverHandler { id: hh }
    MouseArea { id: ma; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { sites.open(row.model.id); win.hideWin() } }
    UiTooltip { target: row; shown: row.hot && !acts.hovering; text: row.model.url }

    WorkGlowDot {
        id: dot
        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
        tone: row.tone; glow: row.model.state === "up"; ring: row.model.state === "down"
        pulse: row.model.checking && !!row.board && row.board.active
    }

    // name + chips / host + checked
    Column {
        anchors { left: dot.right; leftMargin: 12; right: spark.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
        spacing: 5
        Row {
            id: l1
            width: parent.width; spacing: 8
            Text { id: nm; text: row.model.title; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium; elide: Text.ElideRight
                   width: Math.min(implicitWidth, l1.width - chips.width - 8); anchors.verticalCenter: parent.verticalCenter }
            Row {
                id: chips; spacing: 6; anchors.verticalCenter: parent.verticalCenter
                WorkChip {
                    visible: row.model.ssl !== -9999 || row.model.sslErr !== ""
                    icon: row.model.ssl === -9999 ? "shield-off" : row.model.ssl < 14 ? "shield-alert" : "shield-check"
                    text: row.model.ssl !== -9999 ? row.model.ssl + "d" : (row.model.sslErr === "no https" ? "no https" : "SSL error")
                    tone: row.model.ssl === -9999 ? t.danger : row.model.ssl < 14 ? t.warning : t.success
                }
                WorkChip {
                    visible: row.model.wp
                    icon: "panels-top-left"
                    text: "WP " + (row.model.wpVer || "?") + (row.model.outdated ? " → " + row.model.latest : "")
                    tone: row.model.outdated ? t.warning : t.ink2
                }
            }
        }
        Text {
            width: parent.width; elide: Text.ElideRight
            text: row.model.state === "down" && row.model.err !== ""
                  ? row.model.err + "  ·  " + (row.model.checking ? "checking…" : row.board.ago(row.model.checked))
                  : (row.model.name ? row.model.host + "  ·  " : "") + (row.model.checking ? "checking…" : row.board.ago(row.model.checked))
            color: row.model.state === "down" ? t.danger : t.ink3
            font.family: t.mono; font.pixelSize: t.fsMicro
        }
    }

    // sparkline (last 12 checks)
    Row {
        id: spark
        anchors { right: lat.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
        height: 18; spacing: 2
        Repeater {
            model: 12
            Item {
                required property int index
                readonly property int k: index - (12 - row.hist.length)
                readonly property real v: k >= 0 ? row.hist[k] : -2
                width: 3; height: 18
                Rectangle {
                    anchors.bottom: parent.bottom; width: 3; radius: 1
                    height: v === -2 ? 2 : v < 0 ? 18 : Math.max(2, 18 * Math.min(1, v / row.histMax))
                    color: v === -2 ? Qt.alpha(t.ink, .07) : v < 0 ? t.danger : v > 2000 ? t.warning : Qt.alpha(t.ink2, k === row.hist.length - 1 ? .95 : .55)
                }
            }
        }
    }

    // latency readout
    Item {
        id: lat
        width: 78; height: parent.height
        anchors { right: acts.left; rightMargin: 8 }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 3
            Text { id: lv; text: row.model.ms >= 0 ? String(row.model.ms) : (row.model.state === "down" ? "down" : "—")
                   color: row.model.ms < 0 && row.model.state === "down" ? t.danger : row.model.state === "slow" ? t.warning : t.ink
                   font.family: t.mono; font.pixelSize: t.fsTitle; font.features: { "tnum": 1 } }
            Text { visible: row.model.ms >= 0; text: "ms"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.baseline: lv.baseline }
        }
    }

    // actions (fade in; the slot is always reserved so nothing moves)
    Row {
        id: acts
        readonly property bool hovering: ah.hovered
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 2
        opacity: row.hot ? 1 : 0; enabled: row.hot
        Behavior on opacity { NumberAnimation { duration: t.fast } }
        HoverHandler { id: ah }
        UiIconButton { icon: "refresh-cw"; tip: "Check now"; box: 28; iconSize: 15; onClicked: sites.checkNow(row.model.id) }
        UiIconButton { icon: "pencil"; tip: "Edit"; box: 28; iconSize: 15
                       onClicked: row.board.openForm({id: row.model.id, url: row.model.url, name: row.model.name, keyword: row.model.keyword}) }
        WorkConfirmIcon { box: 28; iconSize: 15; label: "Remove site"; onConfirmed: sites.remove(row.model.id) }
    }
}
