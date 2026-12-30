// System → Overview: instrument band (CPU gauge, memory, swap, load, power, network), live process grid, disks + session.
// The process list refreshes every 3 s only while this view is visible; while pointed at / scrolled / armed, rows update in place
// but never re-sort, so nothing moves under the cursor.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "SystemSync.js" as MS

Item {
    id: ov
    property bool active: false
    readonly property var s: win.stats || ({})
    property string sort: "cpu"
    property int armedPid: -1
    property var lastProcs: []
    property bool loaded: false
    readonly property bool frozen: listHover.hovered || plist.moving || armedPid !== -1 || (plist.activeFocus && plist.currentIndex >= 0)
    ListModel { id: procModel }

    function reload() { sys.procsAsync(sort) }
    function apply() { if (frozen) MS.patch(procModel, lastProcs, "pid"); else MS.fill(procModel, lastProcs) }
    function focusMain() { plist.forceActiveFocus() }
    function endProcess(pid) {
        armedPid = -1
        const r = sys.kill(pid, false) || ""
        win.say(r.replace(/^✕\s*/, "").replace(/^!\s*/, "! "))
        reload()
    }
    Connections { target: sys; enabled: ov.active; function onProcsReady(json) { ov.lastProcs = JSON.parse(json); ov.loaded = true; ov.apply() } }
    onFrozenChanged: if (!frozen && active) apply()
    onActiveChanged: if (active) reload()
    onSortChanged: { plist.positionViewAtBeginning(); reload() }
    Timer { interval: 3000; running: ov.active; repeat: true; onTriggered: ov.reload() }

    function tone(p, warn, bad) { return p >= bad ? t.danger : p >= warn ? t.warning : t.ink2 }

    // ── band readout: label/meta, mono value + unit, segmented meter, sub line ──
    component Readout: SystemPanel {
        id: rp
        property string value: "—"
        property string unit: ""
        property string sub: ""
        property real pct: -1
        property color tone: t.ink2
        Layout.fillWidth: true; Layout.preferredWidth: 100; Layout.fillHeight: true
        pad: 12
        Column {
            width: parent.width; spacing: 7
            Row {
                spacing: 3
                Text { id: rv; text: rp.value; color: t.ink; font.family: t.mono; font.pixelSize: 22; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                Text { visible: rp.unit !== ""; text: rp.unit; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.baseline: rv.baseline }
            }
            UiSegMeter { visible: rp.pct >= 0; width: parent.width; pct: rp.pct; tone: rp.tone; cells: 16; cellH: 5 }
            Text { width: parent.width; text: rp.sub; elide: Text.ElideRight; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 } }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 20

        // ── instrument band ──
        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: false; Layout.preferredHeight: 104
            spacing: 8

            SystemPanel {                                      // CPU: tick-ring gauge
                id: cpuP
                Layout.fillWidth: true; Layout.preferredWidth: 175; Layout.fillHeight: true
                pad: 10
                readonly property int cpu: ov.s.cpu ?? 0
                UiGauge {
                    id: cg
                    width: Math.min(parent.height, 84); height: width
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter; verticalCenterOffset: -2 }
                    value: Math.max(0.004, cpuP.cpu / 100)
                    tone: cpuP.cpu >= 90 ? t.danger : t.accent
                    thickness: 2.5
                    Row {
                        anchors.centerIn: parent; spacing: 1
                        Text { id: cv; text: String(ov.s.cpu ?? "—"); color: t.ink; font.family: t.mono; font.pixelSize: 17; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                        Text { text: "%"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.baseline: cv.baseline }
                    }
                }
                Column {
                    anchors { left: cg.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 5
                    Text { text: "CPU"; color: t.ink3; font.pixelSize: t.fsSmall }
                    Row {
                        spacing: 2
                        visible: !!ov.s.temp
                        Text { id: tv; text: String(ov.s.temp || ""); color: (ov.s.temp || 0) >= 90 ? t.danger : (ov.s.temp || 0) >= 80 ? t.warning : t.ink
                               font.family: t.mono; font.pixelSize: 20; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                        Text { text: "°C"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.baseline: tv.baseline }
                    }
                    Text { width: parent.width; elide: Text.ElideRight; text: (ov.s.cores || "—") + " threads"
                           color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                }
            }
            Readout {
                label: "Memory"; meta: (ov.s.mem ?? 0) + "%"
                value: MS.num(ov.s.memUsed)[0]; unit: MS.num(ov.s.memUsed)[1]
                pct: ov.s.mem ?? 0; tone: ov.tone(ov.s.mem ?? 0, 75, 90)
                sub: ov.s.memTotal ? "of " + ov.s.memTotal : ""
            }
            Readout {
                label: "Swap"; value: String(ov.s.swap ?? "—"); unit: "%"
                pct: ov.s.swap ?? 0; tone: ov.tone(ov.s.swap ?? 0, 50, 85)
                sub: (ov.s.swap ?? 0) > 0 ? "in use" : "idle"
            }
            Readout {
                label: "Load"; meta: "1 min"
                value: ov.s.load ? ov.s.load[0].toFixed(2) : "—"
                pct: ov.s.load && ov.s.cores ? Math.min(100, ov.s.load[0] / ov.s.cores * 100) : 0
                tone: ov.s.load && ov.s.cores ? ov.tone(ov.s.load[0] / ov.s.cores * 100, 70, 100) : t.ink2
                sub: ov.s.load ? ov.s.load[1].toFixed(2) + " · " + ov.s.load[2].toFixed(2) : ""
            }
            Readout {
                readonly property bool hasBat: (ov.s.bat ?? -1) >= 0
                label: hasBat ? "Battery" : "Power"; icon: hasBat && ov.s.charging ? "battery-charging" : ""
                value: hasBat ? String(ov.s.bat) : "AC"; unit: hasBat ? "%" : ""
                pct: hasBat ? ov.s.bat : -1
                tone: hasBat && ov.s.bat < 20 && !ov.s.charging ? t.danger : t.success
                sub: !hasBat ? "no battery" : ov.s.charging ? "charging" : ov.s.batLeft ? ov.s.batLeft + " left" : "on battery"
            }
            SystemPanel {                                      // network: down / up rates
                Layout.fillWidth: true; Layout.preferredWidth: 110; Layout.fillHeight: true
                pad: 12
                label: "Network"; icon: win.tog.wifi === false ? "wifi-off" : ""
                Column {
                    width: parent.width; spacing: 4
                    Row {
                        spacing: 6
                        UiIcon { name: "arrow-down"; size: 13; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: ov.s.down || "0B/s"; color: t.ink; font.family: t.mono; font.pixelSize: 15; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                    }
                    Row {
                        spacing: 6
                        UiIcon { name: "arrow-up"; size: 13; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: ov.s.up || "0B/s"; color: t.ink2; font.family: t.mono; font.pixelSize: 15; font.features: { "tnum": 1 } }
                    }
                    Text { width: parent.width; elide: Text.ElideRight; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                           text: win.tog.wifi ? (win.tog.ssid || "Wi-Fi") : (ov.s.ip ? ov.s.ip : "offline") }
                }
            }
        }

        // ── process grid + side column ──
        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: true
            spacing: 20

            Item {
                id: table
                Layout.fillWidth: true; Layout.fillHeight: true
                // columns (right-aligned numbers): [process … flexible] [pid] [cpu] [memory]
                readonly property bool showPid: width >= 520
                readonly property int wMem: 84
                readonly property int wCpu: 72
                readonly property int wPid: showPid ? 64 : 0
                readonly property int xNums: width - 12 - wMem - wCpu - wPid

                UiSection {
                    id: psec
                    width: parent.width; title: "Processes"; count: procModel.count ? String(procModel.count) : ""
                    Row {
                        spacing: 8
                        Item {
                            width: 8; height: 8; anchors.verticalCenter: parent.verticalCenter
                            Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; visible: !ov.frozen; color: Qt.alpha(t.accent, .22) }
                            Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: ov.frozen ? t.ink3 : t.accent }
                        }
                        Text { text: ov.frozen ? (ov.armedPid !== -1 ? "held · confirm to end" : "order held while you point") : "live · every 3 s"
                               color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter }
                    }
                }

                // column heads
                Item {
                    id: heads
                    anchors { left: parent.left; right: parent.right; top: psec.bottom; topMargin: 6 }
                    height: 28
                    component Head: Item {
                        id: hd
                        property string label: ""
                        property string key: ""
                        property bool alignRight: true
                        readonly property bool on: key !== "" && ov.sort === key
                        height: parent.height
                        Row {
                            anchors { right: hd.alignRight ? parent.right : undefined; left: hd.alignRight ? undefined : parent.left; verticalCenter: parent.verticalCenter }
                            spacing: 4
                            UiIcon { visible: hd.on; name: "arrow-down"; size: 12; color: t.accent; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: hd.label; color: hd.on ? t.ink : hh.hovered && hd.key !== "" ? t.ink2 : t.ink3
                                   font.pixelSize: t.fsSmall; font.weight: hd.on ? Font.Medium : Font.Normal; anchors.verticalCenter: parent.verticalCenter }
                        }
                        HoverHandler { id: hh; enabled: hd.key !== ""; cursorShape: Qt.PointingHandCursor }
                        MouseArea { anchors.fill: parent; enabled: hd.key !== ""; onClicked: ov.sort = hd.key }
                        UiTooltip { target: hd; text: "Sort by " + hd.label.toLowerCase(); shown: hh.hovered && !hd.on }
                    }
                    Head { x: 12; width: 120; label: "Process"; alignRight: false }
                    Head { visible: table.showPid; x: table.xNums; width: table.wPid; label: "PID" }
                    Head { x: table.xNums + table.wPid; width: table.wCpu; label: "CPU"; key: "cpu" }
                    Head { x: table.xNums + table.wPid + table.wCpu; width: table.wMem; label: "Memory"; key: "mem" }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: t.line }
                }

                ListView {
                    id: plist
                    anchors { left: parent.left; right: parent.right; top: heads.bottom; bottom: parent.bottom; topMargin: 4 }
                    clip: true; spacing: 0
                    boundsBehavior: Flickable.StopAtBounds
                    pixelAligned: true
                    cacheBuffer: 320
                    model: procModel
                    keyNavigationEnabled: true
                    currentIndex: -1
                    highlightFollowsCurrentItem: false
                    C.ScrollBar.vertical: UiScrollBar {}
                    HoverHandler { id: listHover }
                    Keys.onDeletePressed: {
                        const it = currentItem; if (!it) return
                        if (ov.armedPid === it.pid) ov.endProcess(it.pid); else { ov.armedPid = it.pid; disarm.restart() }
                    }
                    Timer { id: disarm; interval: 3000; onTriggered: ov.armedPid = -1 }

                    delegate: Rectangle {
                        id: pr
                        required property int index
                        required property int pid
                        required property string name
                        required property string user
                        required property real cpu
                        required property string memH
                        required property string cmd
                        readonly property bool hot: rh.hovered
                        readonly property bool cur: plist.activeFocus && plist.currentIndex === index
                        readonly property bool armed: ov.armedPid === pid
                        width: plist.width - 10; height: 32; radius: t.r2
                        color: armed ? Qt.alpha(t.danger, .09) : cur ? Qt.alpha(t.accent, .10) : hot ? Qt.alpha(t.ink, .045) : "transparent"
                        Behavior on color { ColorAnimation { duration: t.fast } }
                        HoverHandler { id: rh }
                        onArmedChanged: if (endBtn.armed !== armed) endBtn.armed = armed      // keyboard (Delete) arms the button too

                        Rectangle { visible: pr.cur; width: 4; height: 4; radius: 2; color: t.accent; x: 3; anchors.verticalCenter: parent.verticalCenter }
                        Row {
                            x: 12; width: table.xNums - 24; anchors.verticalCenter: parent.verticalCenter
                            spacing: 10; clip: true
                            Text { id: pn; text: pr.name; color: t.ink; font.pixelSize: t.fsBody; elide: Text.ElideRight
                                   width: Math.min(implicitWidth, parent.width * 0.6); anchors.verticalCenter: parent.verticalCenter }
                            Text { text: pr.cmd; color: pr.hot || pr.cur ? t.ink3 : t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro
                                   elide: Text.ElideRight; width: Math.max(0, parent.width - pn.width - 10); anchors.verticalCenter: parent.verticalCenter }
                        }
                        Text { visible: table.showPid; x: table.xNums; width: table.wPid; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter
                               text: pr.pid; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                        Item {
                            x: table.xNums + table.wPid; width: table.wCpu; height: parent.height
                            Text { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                   text: pr.cpu.toFixed(1); color: pr.cpu >= 50 ? t.danger : pr.cpu >= 25 ? t.warning : t.ink2
                                   font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                            Rectangle {                        // hairline load bar under the number
                                anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 5 }
                                height: 1; width: Math.max(0, Math.min(1, pr.cpu / 100)) * 44
                                color: pr.cpu >= 25 ? t.warning : t.ink3; opacity: .7
                            }
                        }
                        Text { x: table.xNums + table.wPid + table.wCpu; width: table.wMem - 2; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter
                               text: pr.memH; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }

                        // end action: revealed by opacity on hover over the tail of the process column (no reflow)
                        Rectangle {
                            id: endBox
                            readonly property bool show: pr.hot || pr.armed
                            anchors { right: parent.right; rightMargin: parent.width - table.xNums + 8; verticalCenter: parent.verticalCenter }
                            width: endBtn.width + 16; height: 28
                            color: Qt.tint(t.surface, pr.armed ? Qt.alpha(t.danger, .09) : pr.cur ? Qt.alpha(t.accent, .10) : Qt.alpha(t.ink, .045))
                            opacity: show ? 1 : 0
                            enabled: show
                            Behavior on opacity { NumberAnimation { duration: t.fast } }
                            UiButton {
                                id: endBtn
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                size: "sm"; variant: "danger"; icon: "circle-stop"; text: "End"; confirm: true
                                onArmedChanged: { if (armed) { ov.armedPid = pr.pid; disarm.restart() } else if (ov.armedPid === pr.pid) ov.armedPid = -1 }
                                onClicked: ov.endProcess(pr.pid)
                            }
                            UiTooltip { target: endBox; text: pr.user ? "Send stop to " + pr.name + " · " + pr.user : "Send stop to " + pr.name
                                        shown: endBtn.hovered && !pr.armed; above: true }
                        }
                        MouseArea { anchors.fill: parent; z: -1; onClicked: { plist.currentIndex = pr.index; plist.forceActiveFocus() } }
                    }

                    Column {
                        visible: plist.count === 0
                        anchors.centerIn: parent; spacing: 10
                        Repeater { model: 5; UiSkeleton { width: 280 - index * 30; height: 10 } }
                    }
                }
            }

            // ── side column: disks + session ──
            Flickable {
                id: side
                Layout.fillHeight: true
                Layout.preferredWidth: Math.round(Math.max(220, Math.min(290, ov.width * 0.28)))
                contentHeight: sideCol.height
                clip: true; boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height + 1
                C.ScrollBar.vertical: UiScrollBar {}
                Column {
                    id: sideCol
                    width: side.width; spacing: 12
                    SystemPanel {
                        width: parent.width; height: dcol.height + 52
                        label: "Disks"; meta: (ov.s.disks || []).length + " mounted"
                        Column {
                            id: dcol
                            width: parent.width; spacing: 14
                            Repeater {
                                model: (ov.s.disks || []).length
                                Column {
                                    required property int index
                                    readonly property var d: (ov.s.disks || [])[index] || ({})
                                    width: dcol.width; spacing: 6
                                    Item {
                                        width: parent.width; height: 16
                                        Text { anchors { left: parent.left; right: dp.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                               text: parent.parent.d.mount || ""; elide: Text.ElideMiddle; color: t.ink; font.family: t.mono; font.pixelSize: t.fsSmall }
                                        Text { id: dp; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                               text: (parent.parent.d.pct ?? 0) + "%"; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                                    }
                                    UiSegMeter { width: parent.width; cells: 24; cellH: 6; pct: parent.d.pct || 0; tone: ov.tone(parent.d.pct || 0, 80, 92) }
                                    Text { text: (parent.d.used || "") + " of " + (parent.d.total || ""); color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 } }
                                }
                            }
                        }
                    }
                    SystemPanel {
                        width: parent.width; height: kv.height + 52
                        label: "Session"
                        Column {
                            id: kv
                            width: parent.width; spacing: 8
                            Repeater {
                                model: [["Uptime", ov.s.uptime || "—"],
                                        ["Wi-Fi", win.tog.wifi ? (win.tog.ssid || "on") : "off"],
                                        ["Address", ov.s.ip || "—"],
                                        ["Load 1 · 5 · 15", ov.s.load ? ov.s.load.map(x => x.toFixed(2)).join("  ") : "—"]]
                                Item {
                                    required property var modelData
                                    width: kv.width; height: 18
                                    Text { anchors { left: parent.left; verticalCenter: parent.verticalCenter } text: parent.modelData[0]; color: t.ink3; font.pixelSize: t.fsSmall }
                                    Text { anchors { right: parent.right; verticalCenter: parent.verticalCenter } width: Math.min(implicitWidth, kv.width * 0.6)
                                           horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                                           text: parent.modelData[1]; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                                }
                            }
                        }
                    }
                    Text {
                        width: parent.width; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall; lineHeight: 1.3
                        text: "Click a row and press Delete twice to end a process. Only your own processes can be stopped."
                    }
                }
            }
        }
    }
}
