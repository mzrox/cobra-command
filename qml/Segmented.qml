// Segmented sub-tab bar (ORGANIZE · CLIPBOARD · SYSTEM).
//   Segmented { model: [["planner", "PLANNER", "○"], ...]; current: org.page; counts: ({clip: 5}); onPicked: (k) => org.page = k }
// model rows: [key, LABEL, glyph]  (glyph: a string, or a Nerd-font code point number)
// counts: optional {key: n} — a small accent badge next to the label (hidden when missing or < 0; badges: same, hidden at 0)
import QtQuick
import QtQuick.Controls.Basic

Row {
    id: sg
    property var model: []
    property string current: ""
    property var counts: ({})
    property var badges: ({})
    property var tips: ({})
    signal picked(string key)
    spacing: 4
    height: 30

    Repeater {
        model: sg.model
        Rectangle {
            id: seg
            required property var modelData
            required property int index
            readonly property string key: modelData[0]
            readonly property bool cur: sg.current === key
            readonly property int count: sg.counts[key] !== undefined ? sg.counts[key] : -1
            readonly property int badge: sg.badges[key] || 0
            readonly property bool hot: sma_hh.hovered
            width: segRow.implicitWidth + 26; height: 30; radius: 15
            color: cur ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], sma.pressed ? 0.22 : 0.14)
                 : sma.pressed ? Qt.rgba(1, 1, 1, 0.09) : hot ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
            border.width: 1
            border.color: cur ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : "transparent"
            scale: sma.pressed ? 0.95 : 1
            Behavior on color { ColorAnimation { duration: 70 } }
            Behavior on border.color { ColorAnimation { duration: 70 } }
            Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
            Row {
                id: segRow
                anchors.centerIn: parent
                spacing: 8
                Text { text: typeof seg.modelData[2] === "number" ? String.fromCodePoint(seg.modelData[2]) : (seg.modelData[2] || "")
                       visible: text !== ""
                       color: seg.cur ? c.cyan : seg.hot ? c.soft : c.muted; font.family: c.mono; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter
                       Behavior on color { ColorAnimation { duration: 70 } } }
                Text { text: seg.modelData[1]; color: seg.cur ? c.ice : seg.hot ? c.soft : c.muted; font.family: c.sans; font.pixelSize: 11
                       font.weight: Font.DemiBold; font.letterSpacing: 2; anchors.verticalCenter: parent.verticalCenter
                       Behavior on color { ColorAnimation { duration: 70 } } }
                Rectangle {                                   // neutral count
                    visible: seg.count >= 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: sc.implicitWidth + 12; height: 17; radius: 8.5
                    color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], seg.cur ? 0.16 : 0.08)
                    Text { id: sc; anchors.centerIn: parent; text: seg.count; color: seg.cur ? c.cyan : c.muted; font.family: c.mono; font.pixelSize: 11; font.bold: true }
                }
                Rectangle {                                   // attention badge (e.g. pending updates)
                    visible: seg.badge > 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(17, bc.implicitWidth + 10); height: 17; radius: 8.5
                    color: c.amber
                    Text { id: bc; anchors.centerIn: parent; text: seg.badge > 99 ? "99+" : seg.badge; color: "#1a1200"; font.family: c.mono; font.pixelSize: 10; font.bold: true }
                }
            }
            HoverHandler { id: sma_hh }
            MouseArea { id: sma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sg.picked(seg.key) }
            ToolTip.visible: hot && (sg.tips[key] || "") !== ""; ToolTip.delay: 600; ToolTip.text: sg.tips[key] || ""
        }
    }
}
