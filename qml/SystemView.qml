// System: segmented sub-tabs — Overview (live processes, stats) · Updates · Cleanup · Storage · Startup.
// Only the visible sub-tab polls; the others load on first visit and then sit idle.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Item {
    id: sv
    objectName: "systemView"
    property bool active: false
    property string sub: "overview"
    readonly property var subs: [["overview", "OVERVIEW", 0xF0EE0], ["updates", "UPDATES", 0xF06B0], ["cleanup", "CLEANUP", 0xF00E2],
                                 ["storage", "STORAGE", 0xF02CA], ["startup", "STARTUP", 0xF14DE]]
    property var visited: ({overview: true})
    readonly property bool ovActive: active && sub === "overview"
    function openTab(t) {
        if (t === "downloads") { sub = "storage"; tidyFocus = true }
        else if (t !== "") sub = t
        care.clearPendingTab()
    }
    property bool tidyFocus: false
    onSubChanged: { const v = Object.assign({}, visited); v[sub] = true; visited = v }
    Connections { target: care; function onTabRequested(t) { sv.openTab(t) } }
    Component.onCompleted: if (care.pendingTab !== "") openTab(care.pendingTab)

    property string sort: "cpu"
    property int armedPid: -1
    property var lastProcs: []
    // While the pointer is over the list (or it is scrolling, or a row is armed) rows are
    // updated in place but never re-sorted, so nothing moves under the cursor.
    readonly property bool frozen: listHover.hovered || plist.moving || armedPid !== -1
    ListModel { id: procModel }
    function reload() { sys.procsAsync(sort) }
    function apply() {
        if (frozen) MS.patch(procModel, lastProcs, "pid")     // keep rows where they are, just refresh numbers
        else MS.fill(procModel, lastProcs)                    // re-sort by rewriting rows in place: no moves, no scroll jumps
    }
    Connections { target: sys; function onProcsReady(json) { if (sv.ovActive) { sv.lastProcs = JSON.parse(json); sv.apply() } } }
    onFrozenChanged: if (!frozen && ovActive) apply()              // catch up on ordering as soon as the user lets go
    onOvActiveChanged: if (ovActive) reload()
    onSortChanged: { plist.positionViewAtBeginning(); reload() }
    Timer { interval: 3000; running: sv.ovActive; repeat: true; onTriggered: sv.reload() }
    Timer { id: disarm; interval: 3000; onTriggered: sv.armedPid = -1 }

    component Head: Text {
        property string key: ""
        property string current: ""
        signal picked(string k)
        readonly property bool on: key !== "" && current === key
        color: on ? c.cyan : hma_hh.hovered ? c.soft : c.faint
        font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 1.5
        height: 22; verticalAlignment: Text.AlignVCenter
        Behavior on color { ColorAnimation { duration: 70 } }
        HoverHandler { id: hma_hh }
        MouseArea { id: hma; anchors.fill: parent; enabled: parent.key !== ""; hoverEnabled: true
                    cursorShape: parent.key !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: parent.picked(parent.key) }
    }

    // ── sub-tab bar ──────────────────────────────────────────────────────
    Segmented {
        id: segs
        anchors { left: parent.left; top: parent.top }
        model: sv.subs
        current: sv.sub
        badges: ({updates: care.updateCount || 0})
        onPicked: (k) => sv.sub = k
    }

    StackLayout {
        anchors { left: parent.left; right: parent.right; top: segs.bottom; bottom: parent.bottom; topMargin: 12 }
        currentIndex: ["overview", "updates", "cleanup", "storage", "startup"].indexOf(sv.sub)

    RowLayout {
        spacing: 14

        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 16
            label: "PROCESSES"; glyph: String.fromCodePoint(0xF035B); count: procModel.count
            action: sv.sort === "cpu" ? "SORT: CPU" : "SORT: MEMORY"
            actionTip: "Click a column head to sort"
            onActionClicked: sv.sort = sv.sort === "cpu" ? "mem" : "cpu"
            Item {
                anchors.fill: parent
                Row {                                   // column heads (CPU / MEMORY sort on click)
                    id: heads
                    x: 12; height: 22
                    Head { width: 260; text: "NAME" }
                    Head { width: 80; text: "PID" }
                    Head { width: 80; text: "CPU"; key: "cpu"; current: sv.sort; onPicked: (k) => sv.sort = k }
                    Head { width: 90; text: "MEMORY"; key: "mem"; current: sv.sort; onPicked: (k) => sv.sort = k }
                    Head { width: 120; text: "COMMAND" }
                }
                ListView {
                    id: plist
                    objectName: "procList"
                    anchors { left: parent.left; right: parent.right; top: heads.bottom; bottom: parent.bottom }
                    clip: true; spacing: 1
                    boundsBehavior: Flickable.StopAtBounds
                    flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                    cacheBuffer: 400
                    model: procModel
                    ScrollBar.vertical: ThinBar {}
                    HoverHandler { id: listHover }
                    add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } }
                    displaced: Transition {
                        NumberAnimation { properties: "x,y"; duration: 200; easing.type: Easing.OutCubic }
                        NumberAnimation { property: "opacity"; to: 1; duration: 160 }
                    }
                    delegate: Rectangle {
                        id: pr
                        required property int pid
                        required property string name
                        required property real cpu
                        required property string memH
                        required property string cmd
                        readonly property bool hot: pma_hh.hovered || kma_hh.hovered
                        width: plist.width - (plist.ScrollBar.vertical.visible ? 12 : 0); height: 34; radius: 8
                        color: hot ? c.raised : "transparent"
                        Behavior on color { ColorAnimation { duration: 100 } }
                        HoverHandler { id: pma_hh }
                        MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                        Row {
                            x: 12; anchors.verticalCenter: parent.verticalCenter
                            Text { width: 260; text: pr.name; color: c.ice; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 13 }
                            Text { width: 80; text: pr.pid; color: c.muted; font.family: c.mono; font.pixelSize: 12 }
                            Text { width: 80; text: pr.cpu.toFixed(1) + "%"; color: pr.cpu > 25 ? c.amber : c.soft; font.family: c.mono; font.pixelSize: 12 }
                            Text { width: 90; text: pr.memH; color: c.soft; font.family: c.mono; font.pixelSize: 12 }
                        }
                        Text { anchors { left: parent.left; leftMargin: 522; right: kb.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                               text: pr.cmd; color: pr.hot ? c.muted : c.faint; elide: Text.ElideRight; font.family: c.mono; font.pixelSize: 10 }
                        Rectangle {
                            id: kb
                            readonly property bool armed: sv.armedPid === pr.pid
                            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            width: kt.implicitWidth + 18; height: 22; radius: 11
                            opacity: pr.hot || armed ? 1 : 0
                            visible: opacity > 0
                            scale: kma.pressed ? 0.94 : 1
                            color: armed ? Qt.rgba(1, 0.3, 0.43, kma.pressed ? 0.35 : 0.25) : kma.pressed ? Qt.rgba(1, 0.3, 0.43, 0.22)
                                 : kma_hh.hovered ? Qt.rgba(1, 0.3, 0.43, 0.12) : "transparent"
                            border.width: 1; border.color: Qt.rgba(1, 0.3, 0.43, kma_hh.hovered || armed ? 0.7 : 0.45)
                            Behavior on opacity { NumberAnimation { duration: 110 } }
                            Behavior on color { ColorAnimation { duration: 100 } }
                            Behavior on scale { NumberAnimation { duration: 80 } }
                            Text { id: kt; anchors.centerIn: parent; text: kb.armed ? "sure?" : "end"; color: c.red; font.family: c.mono; font.pixelSize: 11 }
                            HoverHandler { id: kma_hh }
                            MouseArea { id: kma; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (!kb.armed) { sv.armedPid = pr.pid; disarm.restart(); return }
                                            const p = pr.pid
                                            sv.armedPid = -1; win.say(sys.kill(p, false)); sv.reload()
                                        } }
                        }
                    }
                    Empty { visible: plist.count === 0; text: "reading processes…" }
                }
            }
        }

        Flickable {                                     // right column: scrolls instead of squashing DISKS at small window heights
            id: rflick
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 7
            contentHeight: rcol.height
            clip: true
            interactive: contentHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ThinBar {}
        ColumnLayout {
            id: rcol
            width: rflick.width - (rflick.interactive ? 12 : 0)
            height: Math.max(rflick.height, implicitHeight)
            spacing: 14
            Panel {
                Layout.fillWidth: true; Layout.preferredHeight: 204
                label: "CPU · MEMORY"; glyph: String.fromCodePoint(0xF0EE0)
                Column {
                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                    Meter { width: parent.width; label: "CPU  ·  " + (win.stats.cores || "") + " threads"; value: (win.stats.cpu ?? 0) + "%"; pct: win.stats.cpu ?? 0 }
                    Meter { width: parent.width; label: "MEMORY"; value: (win.stats.memUsed || "") + " / " + (win.stats.memTotal || ""); pct: win.stats.mem ?? 0 }
                    Meter { width: parent.width; label: "SWAP"; value: (win.stats.swap ?? 0) + "%"; pct: win.stats.swap ?? 0 }
                    Text { color: c.muted; font.family: c.mono; font.pixelSize: 11; topPadding: 2
                           text: "load " + (win.stats.load ? win.stats.load.join("  ") : "") + (win.stats.temp ? "   ·   " + win.stats.temp + "°C" : "") }
                }
            }
            Panel {
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.minimumHeight: 66 + Math.max(1, (win.stats.disks || []).length) * 40
                label: "DISKS"; glyph: String.fromCodePoint(0xF02CA)
                Column {
                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                    Repeater {                          // count model: meters persist and animate between polls
                        model: (win.stats.disks || []).length
                        Meter { required property int index
                                readonly property var d: (win.stats.disks || [])[index] || ({})
                                width: parent.width; label: d.mount || ""; value: (d.used || "") + " / " + (d.total || ""); pct: d.pct || 0 }
                    }
                }
            }
            Panel {
                Layout.fillWidth: true; Layout.preferredHeight: 150
                label: "NETWORK · POWER"; glyph: String.fromCodePoint(0xF06F3)
                Column {
                    anchors.fill: parent; anchors.leftMargin: 8; spacing: 8
                    Text { color: c.soft; font.family: c.mono; font.pixelSize: 12; text: (win.tog.wifi ? "Wi-Fi  " + (win.tog.ssid || "on") : "Wi-Fi off") + (win.stats.ip ? "   ·   " + win.stats.ip : "") }
                    Text { color: c.soft; font.family: c.mono; font.pixelSize: 12; text: "↓ " + (win.stats.down || "") + "     ↑ " + (win.stats.up || "") }
                    Text { visible: (win.stats.bat ?? -1) >= 0; color: c.soft; font.family: c.mono; font.pixelSize: 12
                           text: "battery " + (win.stats.bat ?? 0) + "%" + (win.stats.charging ? "  ⚡ charging" : win.stats.batLeft ? "  ·  " + win.stats.batLeft + " left" : "") }
                    Text { color: c.muted; font.family: c.mono; font.pixelSize: 12; text: "up " + (win.stats.uptime || "") }
                }
            }
        }
        }
    }

        Loader { active: !!sv.visited.updates; sourceComponent: Component { CareUpdates { active: sv.active && sv.sub === "updates" } } }
        Loader { active: !!sv.visited.cleanup; sourceComponent: Component { CareCleanup { active: sv.active && sv.sub === "cleanup" } } }
        Loader { active: !!sv.visited.storage; sourceComponent: Component { CareStorage { active: sv.active && sv.sub === "storage"; tidyFocus: sv.tidyFocus
                                                                                             onTidySeen: sv.tidyFocus = false } } }
        Loader { active: !!sv.visited.startup; sourceComponent: Component { CareStartup { active: sv.active && sv.sub === "startup" } } }
    }
}
