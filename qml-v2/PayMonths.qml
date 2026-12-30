// Payments → Months: who still owes you (and who you owe), then each month: what came in, what went out (by the day it
// was paid) and what is still owed from payments added that month. Read when shown; nothing runs in the background.
import QtQuick
import QtQuick.Controls.Basic as C

Flickable {
    id: mv
    property var d: ({months: [], owers: [], owe: []})
    signal pickPerson(string who)
    function reload() { d = JSON.parse(pay.months()) }
    contentHeight: col.implicitHeight + 24; clip: true; boundsBehavior: Flickable.StopAtBounds
    C.ScrollBar.vertical: UiScrollBar {}

    component Person: UiRow {
        id: pr
        required property var modelData
        property bool mine: false
        alwaysShowActions: true; icon: mine ? "arrow-up-right" : "arrow-down-left"; iconColor: mine ? t.warning : t.success
        title: modelData.who
        subtitle: modelData.n + (modelData.n > 1 ? " payments" : " payment") + "  ·  since " + modelData.since
        onClicked: mv.pickPerson(modelData.who)
        Text { text: pr.modelData.money; color: t.ink; font.family: t.mono; font.pixelSize: t.fsBody; font.features: { "tnum": 1 }
               anchors.verticalCenter: parent.verticalCenter }
    }
    component Cell: Column {
        property string label
        property string value
        property color tone: t.ink
        width: (mv.width - 200) / 3; spacing: 3
        Text { text: parent.label; color: t.ink3; font.pixelSize: t.fsSmall }
        Text { width: parent.width; text: parent.value || "–"; elide: Text.ElideRight; color: parent.value ? parent.tone : t.ink4
               font.family: t.mono; font.pixelSize: t.fsBody; font.features: { "tnum": 1 } }
    }

    Column {
        id: col
        width: mv.width - 10; spacing: 26
        Column {
            visible: mv.d.owers.length > 0; width: parent.width; spacing: 4
            UiSection { width: parent.width; title: "Who still owes you"; count: String(mv.d.owers.length) }
            Repeater { model: mv.d.owers; Person { width: col.width } }
        }
        Column {
            visible: mv.d.owe.length > 0; width: parent.width; spacing: 4
            UiSection { width: parent.width; title: "Who you still owe"; count: String(mv.d.owe.length) }
            Repeater { model: mv.d.owe; Person { width: col.width; mine: true } }
        }
        Column {
            width: parent.width; spacing: 2
            UiSection { width: parent.width; title: "By month"; subtitle: "came in and went out by the day it was paid" }
            Repeater {
                model: mv.d.months
                Rectangle {
                    id: mr
                    required property var modelData
                    width: col.width; height: 62; radius: t.r2
                    color: mh.hovered ? Qt.alpha(t.ink, .035) : "transparent"
                    HoverHandler { id: mh }
                    Text { x: 12; width: 176; anchors.verticalCenter: parent.verticalCenter; text: mr.modelData.label
                           color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium; elide: Text.ElideRight }
                    Row {
                        x: 200; anchors.verticalCenter: parent.verticalCenter; spacing: 0
                        Cell { label: "Came in" + (mr.modelData.nIn ? "  ·  " + mr.modelData.nIn : ""); value: mr.modelData.in; tone: t.success }
                        Cell { label: "Went out" + (mr.modelData.nOut ? "  ·  " + mr.modelData.nOut : ""); value: mr.modelData.out }
                        Cell { label: "Still owed" + (mr.modelData.nOwed ? "  ·  " + mr.modelData.nOwed : ""); value: mr.modelData.owed; tone: t.warning }
                    }
                }
            }
            UiEmpty { visible: mv.d.months.length === 0; anchors.horizontalCenter: parent.horizontalCenter; topPadding: 20
                      icon: "calendar"; text: "Nothing paid or owed yet" }
        }
    }
}
