// Home card: morning briefing (briefing.py via ctx brief) — greeting, weather, today, focus, health, AI one-liner.
import QtQuick
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    property var d: ({})
    property string _raw: ""
    function load() { const j = brief.data(); if (j === _raw) return; _raw = j; d = JSON.parse(j) }
    readonly property bool live: visible && !!home && home.shown
    onLiveChanged: if (live) brief.refresh()
    Component.onCompleted: { load(); brief.refresh() }
    Connections { target: brief; function onChanged() { card.load() } }
    Connections { target: pim; enabled: card.visible; function onChanged() { brief.refreshNow() } }
    Timer { interval: 300000; repeat: true; running: card.live; onTriggered: brief.refreshNow() }   // greeting / time of day

    function g(cp) { return String.fromCodePoint(cp) }
    function hm(m) { return m >= 60 ? Math.floor(m / 60) + "h " + (m % 60) + "m" : m + "m" }
    readonly property string focusLine: {
        const f = []
        if (d.focusToday) f.push(hm(d.focusToday) + " today")
        if (d.focusYesterday) f.push(hm(d.focusYesterday) + " yesterday")
        return f.length ? "focus " + f.join(" · ") : ""
    }

    Column {
        anchors.fill: parent
        anchors.leftMargin: 8; anchors.rightMargin: 6; anchors.topMargin: 2
        spacing: 6

        Item {                                                   // greeting · date ········ weather · read
            width: parent.width; height: 26
            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: 10
                Text { id: greet; text: card.d.greeting || "Hello"; color: c.ice; font.family: c.sans; font.pixelSize: 17; font.weight: Font.DemiBold }
                Text { anchors.baseline: greet.baseline; text: card.d.date || ""; color: c.muted; font.family: c.sans; font.pixelSize: 12 }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 8
                Row {
                    visible: !!card.d.wx
                    spacing: 6
                    anchors.verticalCenter: parent.verticalCenter
                    Text { text: card.d.wx ? card.g(card.d.wx.glyph) : ""; color: c.cyan; font.family: c.mono; font.pixelSize: 16; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: card.d.wx ? card.d.wx.temp + "°" : ""; color: c.ice; font.family: c.mono; font.pixelSize: 14; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                }
                Rectangle {                                      // read it to me (only when voice can speak)
                    visible: !!card.d.canSpeak
                    width: 26; height: 26; radius: 13
                    color: rdma.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.26) : rdma_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.15) : "transparent"
                    border.width: 1; border.color: rdma_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35) : c.line
                    scale: rdma.pressed ? 0.95 : 1
                    Behavior on color { ColorAnimation { duration: 70 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                    Text { anchors.centerIn: parent; text: card.g(0xF057E); color: rdma_hh.hovered ? c.cyan : c.soft; font.family: c.mono; font.pixelSize: 14 }
                    HoverHandler { id: rdma_hh }
                    MouseArea { id: rdma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: brief.speak() }
                    ToolTip.visible: rdma_hh.hovered; ToolTip.delay: 500; ToolTip.text: "read it to me"
                }
            }
        }

        Item {                                                   // tasks
            width: parent.width; height: 20
            Row {
                id: tchips
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Chip { visible: (card.d.due || 0) > 0; text: card.d.due + " due"; tint: c.amber }
                Chip { visible: (card.d.overdue || 0) > 0; text: card.d.overdue + " overdue"; tint: c.red }
                Chip { visible: (card.d.due || 0) + (card.d.overdue || 0) === 0; text: "nothing due"; tint: c.green }
            }
            Text {
                anchors { left: tchips.right; leftMargin: 10; right: parent.right; verticalCenter: parent.verticalCenter }
                text: (card.d.tasks || []).join("  ·  "); color: c.soft; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 12
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.go("organize") }
        }

        Text {                                                   // next reminder
            visible: !!card.d.rem
            width: parent.width; elide: Text.ElideRight
            textFormat: Text.PlainText
            text: card.d.rem ? "◷  " + card.d.rem.title + "   " + (card.d.rem.when || card.d.rem.left) : ""
            color: c.soft; font.family: c.sans; font.pixelSize: 12
        }

        Text {                                                   // weather detail · focus · health · updates
            width: parent.width; elide: Text.ElideRight
            color: card.d.healthWarn ? c.amber : c.muted; font.family: c.mono; font.pixelSize: 11
            text: [(card.d.updates || 0) > 0 ? card.d.updates + " updates" : "", card.focusLine,
                   card.d.wx ? card.d.wx.desc.toLowerCase() + (card.d.wx.rain ? " · rain " + card.d.wx.rain + "%" : "") : "",
                   card.d.health || ""].filter(s => s !== "").join("   ·   ")
        }

        Text {                                                   // AI one-liner (fast local model, once per morning)
            visible: (card.d.ai || "") !== ""
            width: parent.width; elide: Text.ElideRight
            text: card.d.ai || ""; color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.85)
            font.family: c.sans; font.pixelSize: 12; font.italic: true
        }
    }
}
