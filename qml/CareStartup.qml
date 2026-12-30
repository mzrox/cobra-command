// System → Startup: autostart entries (KDE way: Hidden=true override), systemd --user units, boot time.
// Entries that belong to the COBRA/Midnight HUD setup or to KDE itself need a second click to disable.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Item {
    id: su
    property bool active: false
    property var d: ({})
    // in-place models: flipping a switch refreshes the data but keeps the list's scroll position and the delegates
    ListModel { id: aModel }
    ListModel { id: uModel }
    onDChanged: { MS.sync(aModel, d.autostart || [], "id"); MS.sync(uModel, d.units || [], "name") }
    property string warn: ""
    function g(cp) { return String.fromCodePoint(cp) }
    function secs(t) {                                   // "1min 2.3s" | "2.899s" | "837ms" → seconds
        let s = 0
        const m = /([\d.]+)min/.exec(t); if (m) s += parseFloat(m[1]) * 60
        const ms = /([\d.]+)ms/.exec(t); if (ms) return s + parseFloat(ms[1]) / 1000
        const x = /([\d.]+)s/.exec(t.replace(/[\d.]+min/, "")); if (x) s += parseFloat(x[1])
        return s
    }
    onActiveChanged: if (active) care.startupAsync()
    Component.onCompleted: { const j = care.startupCached(); if (j !== "{}") d = JSON.parse(j) }
    Connections { target: care; function onStartupReady(json) { su.d = JSON.parse(json) } }
    Timer { id: warnT; interval: 3200; onTriggered: su.warn = "" }
    function warnFor(row) {
        warn = row.protected ? (row.name || row.id) + " is part of your desktop setup — click again to disable"
                             : (row.name || row.id) + " is a core desktop component — click again to disable"
        warnT.restart()
    }

    component Row2: Rectangle {
        id: r
        property string icon: ""
        property string glyph: ""
        property string title
        property string sub
        property string tag: ""
        property color tagTint: c.muted
        property bool on: true
        property bool guard: false
        signal flip(bool want)
        signal armedNow()
        width: ListView.view ? ListView.view.width - (ListView.view.ScrollBar.vertical.visible ? 12 : 0) : 100
        height: 46; radius: 10
        color: rma_hh.hovered || sw.hot ? c.raised : "transparent"
        opacity: on ? 1 : 0.6
        Behavior on color { ColorAnimation { duration: 100 } }
        Behavior on opacity { NumberAnimation { duration: 150 } }
        HoverHandler { id: rma_hh }
        MouseArea { id: rma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
        Image { id: ri; visible: r.icon !== ""; x: 10; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22
                source: r.icon !== "" ? "image://icon/" + r.icon : ""; sourceSize: Qt.size(44, 44); asynchronous: true }
        Text { visible: r.icon === ""; x: 12; anchors.verticalCenter: parent.verticalCenter; text: r.glyph; color: r.on ? c.cyan : c.muted
               font.family: c.mono; font.pixelSize: 16 }
        Column {
            anchors { left: parent.left; leftMargin: 42; right: tagC.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 2
            Text { width: parent.width; text: r.title; color: c.ice; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 13 }
            Text { width: parent.width; text: r.sub; color: c.faint; elide: Text.ElideRight; font.family: c.mono; font.pixelSize: 10 }
        }
        Chip { id: tagC; visible: r.tag !== ""; anchors { right: sw.left; rightMargin: 10; verticalCenter: parent.verticalCenter } text: r.tag; tint: r.tagTint }
        CareSwitch { id: sw; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                     on: r.on; guard: r.guard; onToggled: (w) => r.flip(w); onArmedChanged: if (armed) r.armedNow() }
    }

    Text {                                               // guard warning
        id: warnBar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: su.warn !== "" ? 26 : 0
        opacity: su.warn !== "" ? 1 : 0
        Behavior on height { NumberAnimation { duration: 140 } }
        Behavior on opacity { NumberAnimation { duration: 140 } }
        text: "⚠  " + su.warn; color: c.amber; font.family: c.mono; font.pixelSize: 12; leftPadding: 6
        verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
    }

    RowLayout {
        anchors { left: parent.left; right: parent.right; top: warnBar.bottom; bottom: parent.bottom }
        spacing: 14

        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 10
            label: "AUTOSTART"; glyph: su.g(0xF0425); count: (su.d.autostart || []).filter(a => a.enabled).length
            action: "↻"; actionTip: "Reload"; onActionClicked: care.startupAsync()
            ListView {
                id: alist
                anchors.fill: parent
                clip: true; spacing: 1
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                ScrollBar.vertical: ThinBar {}
                model: aModel
                delegate: Row2 {
                    required property var model
                    icon: model.icon; title: model.name; sub: model.id + (model.comment ? "  ·  " + model.comment : "")
                    tag: model.protected ? "your setup" : model.core ? "kde core" : model.source === "user" ? "" : model.source
                    tagTint: model.protected ? c.cyan : model.core ? c.amber : c.muted
                    on: model.enabled; guard: model.protected || model.core
                    onArmedNow: su.warnFor(model)
                    onFlip: (w) => care.setAutostart(model.id, w)
                }
                Empty { visible: alist.count === 0; text: su.d.autostart === undefined ? "reading autostart…" : "no autostart entries" }
            }
        }

        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 9
            label: "USER SERVICES"; glyph: su.g(0xF048B); count: (su.d.units || []).filter(u => u.enabled).length
            ListView {
                id: ulist
                anchors.fill: parent
                clip: true; spacing: 1
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                ScrollBar.vertical: ThinBar {}
                model: uModel
                delegate: Row2 {
                    required property var model
                    glyph: model.name.endsWith(".timer") ? su.g(0xF051B) : model.name.endsWith(".socket") ? su.g(0xF0318) : su.g(0xF0493)
                    title: model.name; sub: (model.desc || "") + (model.active ? "  ·  " + model.active : "")
                    tag: model.protected ? "your setup" : model.core ? "core" : ""
                    tagTint: model.protected ? c.cyan : c.amber
                    on: model.enabled; guard: model.protected || model.core
                    onArmedNow: su.warnFor({name: model.name, protected: model.protected})
                    onFlip: (w) => care.setUnit(model.name, w)
                }
                Empty { visible: ulist.count === 0; text: su.d.units === undefined ? "reading systemctl --user…" : "no user services" }
            }
        }

        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 7
            label: "BOOT TIME"; glyph: su.g(0xF14DE)
            Column {
                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                spacing: 10
                Text { text: su.d.total || (su.d.units === undefined ? "…" : "n/a"); color: su.d.total ? c.ice : c.faint; font.family: c.mono; font.pixelSize: 28; font.bold: true }
                Item {                                       // firmware · loader · kernel · userspace as one stacked bar
                    width: parent.width; height: 8
                    readonly property var parts: su.d.parts || []
                    readonly property real tot: parts.reduce((a, p) => a + su.secs(p.t), 0) || 1
                    Row {
                        anchors.fill: parent; spacing: 2
                        Repeater {
                            model: parent.parent.parts
                            Rectangle {
                                required property var modelData
                                required property int index
                                width: Math.max(2, (parent.width - 6) * su.secs(modelData.t) / parent.parent.tot); height: 8; radius: 4
                                color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.9 - index * 0.2)
                            }
                        }
                    }
                }
                Flow {
                    width: parent.width; spacing: 10
                    Repeater {
                        model: su.d.parts || []
                        Text { required property var modelData; required property int index
                               text: modelData.what + " " + modelData.t; color: index === 3 ? c.soft : c.muted; font.family: c.mono; font.pixelSize: 10 }
                    }
                }
                Rectangle { width: parent.width; height: 1; color: c.line }
                Text { text: "SLOWEST AT LOGIN"; color: c.muted; font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 1.5 }
                Repeater {
                    model: su.d.blame || []
                    Item {
                        required property var modelData
                        required property int index
                        readonly property real topT: su.d.blame && su.d.blame.length ? su.secs(su.d.blame[0].t) : 1
                        width: parent.width; height: 28
                        Text { width: parent.width - 60; text: modelData.unit.replace(/\.service$/, ""); color: c.soft; elide: Text.ElideRight
                               font.family: c.sans; font.pixelSize: 11 }
                        Text { anchors.right: parent.right; text: modelData.t; color: su.secs(modelData.t) > 2 ? c.amber : c.muted; font.family: c.mono; font.pixelSize: 11 }
                        Rectangle { anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 4 } height: 3; radius: 1.5
                                    width: parent.width * su.secs(modelData.t) / Math.max(0.001, parent.topT)
                                    color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) }
                    }
                }
                Text { width: parent.width; wrapMode: Text.WordWrap; color: c.faint; font.family: c.sans; font.pixelSize: 10
                       text: "user session services (systemd-analyze --user blame)" }
            }
        }
    }
}
