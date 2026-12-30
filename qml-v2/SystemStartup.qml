// System → Startup: autostart entries (KDE way: Hidden=true override) and systemd --user units as one toggle list,
// boot time as a segmented bar (firmware · loader · kernel · userspace) and the slowest login services.
// Entries that belong to the COBRA setup or to the desktop itself need a second click to disable (warning shown in the row).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "SystemSync.js" as MS

Item {
    id: su
    property bool active: false
    property var d: ({})
    property string armedKey: ""
    readonly property var autostart: d.autostart || []
    readonly property var units: d.units || []
    ListModel { id: rowModel }
    function rebuild() {
        const rows = []
        for (const a of (d.autostart || []))
            rows.push({key: "a:" + a.id, kind: "Autostart", ident: a.id, name: a.name || a.id, sub: a.id + (a.comment ? "  ·  " + a.comment : ""),
                       icon: a.icon || "", on: !!a.enabled, prot: !!a.protected, core: !!a.core, source: a.source || ""})
        for (const u of (d.units || []))
            rows.push({key: "u:" + u.name, kind: "User services", ident: u.name, name: u.name, sub: (u.desc || "") + (u.active ? "  ·  " + u.active : ""),
                       icon: "", on: !!u.enabled, prot: !!u.protected, core: !!u.core, source: ""})
        MS.sync(rowModel, rows, "key")
    }
    onDChanged: rebuild()
    onActiveChanged: if (active) care.startupAsync()
    Component.onCompleted: { const j = care.startupCached(); if (j !== "{}") d = JSON.parse(j) }
    Connections { target: care; function onStartupReady(json) { su.d = JSON.parse(json) } }
    Timer { id: disarm; interval: 3200; onTriggered: su.armedKey = "" }
    function focusMain() { list.forceActiveFocus() }
    function flip(r) {
        if (r.on && (r.prot || r.core) && armedKey !== r.key) { armedKey = r.key; disarm.restart(); return }
        armedKey = ""
        const want = !r.on
        rowModel.setProperty(r.index, "on", want)                          // optimistic; the rescan confirms
        if (r.key.startsWith("a:")) care.setAutostart(r.ident, want); else care.setUnit(r.ident, want)
    }

    RowLayout {
        anchors.fill: parent
        spacing: 24

        // ── toggles ──
        ListView {
            id: list
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; boundsBehavior: Flickable.StopAtBounds; pixelAligned: true
            model: rowModel
            currentIndex: -1; keyNavigationEnabled: true
            C.ScrollBar.vertical: UiScrollBar {}
            section.property: "kind"
            section.delegate: Item {
                required property string section
                width: list.width - 10; height: 44
                UiSection {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
                    title: parent.section
                    count: { const xs = parent.section === "Autostart" ? su.autostart : su.units
                             return xs.filter(x => x.enabled).length + " of " + xs.length + " on" }
                }
            }
            Keys.onSpacePressed: { if (currentItem) su.flip(currentItem) }
            Keys.onReturnPressed: { if (currentItem) su.flip(currentItem) }
            delegate: Rectangle {
                id: r
                required property int index
                required property string key
                required property string ident
                required property string name
                required property string sub
                required property string icon
                required property bool on
                required property bool prot
                required property bool core
                required property string source
                readonly property bool isUnit: key.startsWith("u:")
                readonly property bool armed: su.armedKey === key
                readonly property bool cur: list.activeFocus && list.currentIndex === index
                width: list.width - 10; height: 50; radius: t.r2
                color: armed ? Qt.alpha(t.warning, .07) : cur ? Qt.alpha(t.accent, .10) : rh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                Behavior on color { ColorAnimation { duration: t.fast } }
                HoverHandler { id: rh }
                Rectangle { visible: r.cur; width: 4; height: 4; radius: 2; color: t.accent; x: 3; anchors.verticalCenter: parent.verticalCenter }
                Item {
                    id: lead
                    width: 24; height: 24; x: 12; anchors.verticalCenter: parent.verticalCenter
                    opacity: r.on ? 1 : 0.5
                    Image { anchors.fill: parent; visible: !r.isUnit; source: !r.isUnit && r.icon ? "image://icon/" + r.icon : ""; sourceSize: Qt.size(48, 48); asynchronous: true }
                    UiIcon { anchors.centerIn: parent; visible: r.isUnit; size: 16; color: r.on ? t.ink2 : t.ink3
                             name: r.ident.endsWith(".timer") ? "timer" : r.ident.endsWith(".socket") ? "plug" : "cog" }
                }
                Column {
                    anchors { left: lead.right; leftMargin: 12; right: tags.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 3
                    Text { width: parent.width; text: r.name; color: r.on ? t.ink : t.ink3; elide: Text.ElideRight; font.pixelSize: t.fsBody; font.weight: Font.Medium }
                    Row {
                        width: parent.width; spacing: 6
                        UiIcon { visible: r.armed; name: "triangle-alert"; size: 12; color: t.warning; anchors.verticalCenter: parent.verticalCenter }
                        Text { width: parent.width - (r.armed ? 18 : 0); elide: Text.ElideRight; font.pixelSize: t.fsMicro
                               font.family: r.armed ? t.sans : t.mono; color: r.armed ? t.warning : t.ink3
                               text: r.armed ? (r.prot ? "Part of your COBRA setup — click again to disable" : "A core desktop component — click again to disable") : r.sub }
                    }
                }
                Row {
                    id: tags
                    anchors { right: tg.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    UiBadge { visible: r.prot; text: "Your setup"; icon: "shield-check"; tone: "info" }
                    UiBadge { visible: r.core; text: r.isUnit ? "Core" : "KDE core"; icon: "lock"; tone: "warning" }
                    UiBadge { visible: !r.prot && !r.core && (r.source === "system" || r.source === "override"); text: r.source }
                }
                UiToggle {
                    id: tg
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    on: r.on
                    onToggled: { list.currentIndex = r.index; su.flip(r) }
                    Rectangle { anchors.fill: parent; anchors.margins: -3; radius: height; color: "transparent"; border.width: 1.5
                                border.color: t.warning; visible: r.armed }
                }
            }
            UiEmpty {
                anchors.centerIn: parent; visible: list.count === 0
                icon: su.d.units === undefined ? "loader-circle" : "rocket"
                text: su.d.units === undefined ? "Reading autostart and user services…" : "Nothing starts with your session"
            }
        }

        // ── boot time ──
        Flickable {
            id: side
            Layout.fillHeight: true
            Layout.preferredWidth: Math.round(Math.max(260, Math.min(340, su.width * 0.34)))
            contentHeight: sideCol.height
            clip: true; boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height + 1
            C.ScrollBar.vertical: UiScrollBar {}
            Column {
                id: sideCol
                width: side.width; spacing: 16

                SystemPanel {
                    id: boot
                    width: parent.width; height: bootCol.height + 54
                    label: "Boot time"; icon: "timer"; meta: "systemd-analyze"
                    readonly property var parts: su.d.parts || []
                    readonly property real tot: parts.reduce((a, p) => a + MS.secs(p.t), 0) || 1
                    readonly property var tones: [Qt.alpha(t.ink, .28), Qt.alpha(t.ink, .45), t.ink3, t.accent]
                    // cell ranges per part across a fixed number of cells
                    readonly property int cells: 40
                    readonly property var ranges: {
                        const out = []; let acc = 0
                        for (let i = 0; i < parts.length; i++) {
                            const a = Math.round(acc / tot * cells); acc += MS.secs(parts[i].t)
                            out.push([a, Math.max(a + 1, Math.round(acc / tot * cells))])
                        }
                        return out
                    }
                    function partOf(c) { for (let i = 0; i < ranges.length; i++) if (c >= ranges[i][0] && c < ranges[i][1]) return i; return -1 }
                    Column {
                        id: bootCol
                        width: parent.width; spacing: 12
                        Row {
                            spacing: 4
                            Text { id: bt; text: su.d.total ? MS.num(su.d.total.replace(/min /, "m "))[0] : (su.d.units === undefined ? "…" : "n/a")
                                   color: su.d.total ? t.ink : t.ink3; font.family: t.mono; font.pixelSize: 32; font.weight: Font.Light; font.features: { "tnum": 1 } }
                            Text { text: su.d.total ? MS.num(su.d.total.replace(/min /, "m "))[1] : ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsBody; anchors.baseline: bt.baseline }
                        }
                        Row {                                      // segmented bar: one cell run per phase
                            width: parent.width; spacing: 2
                            Repeater {
                                model: boot.parts.length ? boot.cells : 0
                                Rectangle {
                                    required property int index
                                    readonly property int part: boot.partOf(index)
                                    width: (bootCol.width - (boot.cells - 1) * 2) / boot.cells; height: 12; radius: 1
                                    color: part >= 0 ? boot.tones[Math.min(3, part + (4 - boot.parts.length))] : Qt.alpha(t.ink, .07)
                                }
                            }
                        }
                        Grid {
                            width: parent.width; columns: 2; columnSpacing: 12; rowSpacing: 6
                            Repeater {
                                model: boot.parts
                                Row {
                                    required property var modelData
                                    required property int index
                                    width: (bootCol.width - 12) / 2; spacing: 6
                                    Rectangle { width: 8; height: 8; radius: 1; anchors.verticalCenter: parent.verticalCenter
                                                color: boot.tones[Math.min(3, parent.index + (4 - boot.parts.length))] }
                                    Text { text: parent.modelData.what; color: t.ink2; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: parent.modelData.t; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter }
                                }
                            }
                        }
                    }
                }

                Column {
                    width: parent.width; spacing: 8
                    UiSection { width: parent.width; title: "Slowest at login" }
                    Repeater {
                        model: su.d.blame || []
                        Item {
                            required property var modelData
                            readonly property real topT: su.d.blame && su.d.blame.length ? MS.secs(su.d.blame[0].t) : 1
                            readonly property real sec: MS.secs(modelData.t)
                            width: parent.width; height: 30
                            Text { anchors { left: parent.left; right: btv.left; rightMargin: 10; top: parent.top; topMargin: 4 }
                                   text: parent.modelData.unit.replace(/\.service$/, ""); color: t.ink2; elide: Text.ElideRight; font.pixelSize: t.fsSmall }
                            Row {
                                id: btv; anchors { right: parent.right; top: parent.top; topMargin: 4 }
                                spacing: 4
                                UiIcon { visible: parent.parent.sec > 2; name: "turtle"; size: 12; color: t.warning; anchors.verticalCenter: parent.verticalCenter }
                                Text { text: parent.parent.modelData.t; color: parent.parent.sec > 2 ? t.warning : t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall
                                       font.features: { "tnum": 1 } }
                            }
                            Rectangle { anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 3 } height: 2; radius: 1
                                        width: parent.width * Math.min(1, parent.sec / Math.max(0.001, parent.topT)); color: Qt.alpha(t.ink, .22) }
                        }
                    }
                    Text { visible: (su.d.blame || []).length === 0; text: su.d.units === undefined ? "Measuring…" : "No timing data"; color: t.ink3; font.pixelSize: t.fsSmall }
                    Text { width: parent.width; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall; lineHeight: 1.3; topPadding: 4
                           text: "Your session’s services (systemd-analyze --user blame). Turning an entry off takes effect at the next login." }
                }
            }
        }
    }
}
