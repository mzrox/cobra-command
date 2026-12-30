// System → Storage: disk meters per mount, biggest-folders explorer for $HOME (background scan, cached 24 h) with breadcrumb
// drill-down, and a side panel switching between Downloads tidy and files over 200 MB.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C

Item {
    id: st
    property bool active: false
    property bool tidyFocus: false
    signal tidySeen()
    property var mounts: []
    property var meta: ({})
    property var prog: ({})
    property bool scanning: false
    property var cur: ({items: []})
    property string side: "downloads"                          // downloads | big
    property bool flashing: false
    readonly property var bigFiles: meta.bigFiles || []

    function open(path) { cur = JSON.parse(care.folder(path)); flist.currentIndex = -1; flist.positionViewAtBeginning() }
    function rescan() { if (scanning) care.cancelScan(); else { scanning = true; prog = ({}); care.scanAsync(true) } }
    function focusMain() { flist.forceActiveFocus() }
    function tone(p) { return p >= 92 ? t.danger : p >= 80 ? t.warning : t.ink2 }
    function crumbs() {
        if (!cur.path) return []
        const lab = cur.label || "~"
        if (!lab.startsWith("~")) return [{name: lab, path: cur.path}]
        const home = cur.path.slice(0, cur.path.length - (lab.length - 1)).replace(/\/$/, "")
        const parts = lab.split("/").slice(1).filter(x => x !== "")
        const out = [{name: "~", path: home}]
        let p = home
        for (const x of parts) { p += "/" + x; out.push({name: x, path: p}) }
        return out
    }
    function seeTidy() { side = "downloads"; flashing = true; flashT.restart(); Qt.callLater(st.tidySeen) }
    onTidyFocusChanged: if (tidyFocus) seeTidy()
    Component.onCompleted: { if (tidyFocus) seeTidy(); scanning = care.scanning() }
    Timer { id: flashT; interval: 1400; onTriggered: st.flashing = false }

    onActiveChanged: if (active) { care.mountsAsync(); if (!meta.ts) scanning = true; care.scanAsync(false) }
    Connections {
        target: care
        function onMountsReady(json) { st.mounts = JSON.parse(json) }
        function onScanProgress(json) { st.prog = JSON.parse(json); st.scanning = true }
        function onScanReady(json) {
            const m = JSON.parse(json)
            st.scanning = false
            if (m.cancelled) return
            const first = !st.meta.ts || st.meta.ts !== m.ts
            st.meta = m
            if (first || !st.cur.ok) st.open(st.cur.ok ? st.cur.path : "")
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 20

        // ── disks ──
        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: false; Layout.preferredHeight: 84
            spacing: 8
            Repeater {
                model: Math.max(1, Math.min(4, st.mounts.length))
                SystemPanel {
                    id: dp
                    required property int index
                    readonly property var m: st.mounts[index] || ({})
                    Layout.fillWidth: true; Layout.fillHeight: true
                    pad: 12
                    label: m.mount || "Reading disks…"; icon: "hard-drive"
                    meta: m.fs ? m.fs + " · " + m.dev : ""
                    Column {
                        width: parent.width; spacing: 7
                        visible: !!dp.m.mount
                        Item {
                            width: parent.width; height: 20
                            Row {
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                spacing: 3
                                Text { id: pv; text: String(Math.round(dp.m.pct || 0)); color: t.ink; font.family: t.mono; font.pixelSize: 18; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                                Text { text: "%"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.baseline: pv.baseline }
                            }
                            Text { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                   width: Math.min(implicitWidth, parent.width - 60); elide: Text.ElideRight; horizontalAlignment: Text.AlignRight
                                   text: (dp.m.used || "") + " of " + (dp.m.total || "") + " · " + (dp.m.free || "") + " free"
                                   color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 } }
                        }
                        UiSegMeter { width: parent.width; cells: 32; cellH: 6; pct: dp.m.pct || 0; tone: st.tone(dp.m.pct || 0) }
                    }
                    UiTooltip { target: dp; text: dp.m.covers ? "Also holds " + dp.m.covers : ""; shown: hov.hovered && !!dp.m.covers; above: false }
                    HoverHandler { id: hov }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: true
            spacing: 24

            // ── biggest folders ──
            Item {
                id: ex
                Layout.fillWidth: true; Layout.fillHeight: true

                UiSection {
                    id: exHead
                    width: parent.width; title: "Biggest folders"
                    subtitle: st.meta.ts && ex.width > 470 ? "scanned " + Qt.formatTime(new Date(st.meta.ts * 1000), "HH:mm") : ""
                    UiButton { size: "sm"; variant: "ghost"; icon: st.scanning ? "square" : "refresh-cw"; text: st.scanning ? "Stop" : "Rescan"
                               onClicked: st.rescan() }
                    UiButton { size: "sm"; variant: "ghost"; icon: "folder-open"; text: "Open"; visible: !!st.cur.ok; onClicked: care.openPath(st.cur.path) }
                }

                // breadcrumb + folder size
                Item {
                    id: crumbBar
                    anchors { left: parent.left; right: parent.right; top: exHead.bottom; topMargin: 6 }
                    height: 30
                    UiIconButton { id: upBtn; icon: "corner-left-up"; tip: "Up one folder (Backspace)"; box: 26; iconSize: 14
                                   enabled: !!st.cur.parent; anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                   onClicked: st.open(st.cur.parent) }
                    Row {
                        anchors { left: upBtn.right; leftMargin: 6; right: tot.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        spacing: 2; clip: true
                        Repeater {
                            model: st.crumbs()
                            Row {
                                id: cr
                                required property var modelData
                                required property int index
                                readonly property bool last: index === st.crumbs().length - 1
                                spacing: 2
                                UiIcon { visible: cr.index > 0; name: "chevron-right"; size: 12; color: t.ink4; anchors.verticalCenter: parent.verticalCenter }
                                Rectangle {
                                    width: ctx.implicitWidth + 10; height: 24; radius: t.r1
                                    color: !cr.last && crh.hovered ? Qt.alpha(t.ink, .07) : "transparent"
                                    Text { id: ctx; anchors.centerIn: parent; text: cr.modelData.name; color: cr.last ? t.ink : crh.hovered ? t.ink : t.ink3
                                           font.family: t.mono; font.pixelSize: t.fsSmall }
                                    HoverHandler { id: crh; enabled: !cr.last; cursorShape: Qt.PointingHandCursor }
                                    MouseArea { anchors.fill: parent; enabled: !cr.last; onClicked: st.open(cr.modelData.path) }
                                }
                            }
                        }
                    }
                    Text { id: tot; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                           text: st.cur.sizeH || ""; color: t.ink; font.family: t.mono; font.pixelSize: t.fsBody; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: t.line }
                }

                // compact progress while re-scanning over existing results
                Item {
                    id: progStrip
                    visible: st.scanning && flist.count > 0
                    anchors { left: parent.left; right: parent.right; top: crumbBar.bottom; topMargin: 8 }
                    height: visible ? 40 : 0
                    UiGauge { id: sg; width: 36; height: 36; ticks: 30; thickness: 2; live: true; anchors.verticalCenter: parent.verticalCenter
                              value: Math.max(0.01, (st.prog.done || 0) / Math.max(1, st.prog.of || 1)) }
                    Text { anchors { left: sg.right; leftMargin: 10; right: parent.right; verticalCenter: parent.verticalCenter }
                           elide: Text.ElideMiddle; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }
                           text: "Scanning " + (st.prog.cur || "~") + " · " + (st.prog.dirs || 0).toLocaleString(Qt.locale(), "f", 0) + " folders · " + (st.prog.bytesH || "0B") }
                }

                ListView {
                    id: flist
                    anchors { left: parent.left; right: parent.right; top: progStrip.visible ? progStrip.bottom : crumbBar.bottom; bottom: parent.bottom; topMargin: 6 }
                    clip: true; boundsBehavior: Flickable.StopAtBounds; pixelAligned: true
                    model: st.cur.items || []
                    currentIndex: -1; keyNavigationEnabled: true
                    C.ScrollBar.vertical: UiScrollBar {}
                    Keys.onReturnPressed: { const f = (st.cur.items || [])[currentIndex]; if (f && f.drill) st.open(f.path) }
                    Keys.onEnterPressed: { const f = (st.cur.items || [])[currentIndex]; if (f && f.drill) st.open(f.path) }
                    Keys.onPressed: (e) => { if (e.key === Qt.Key_Backspace && st.cur.parent) { st.open(st.cur.parent); e.accepted = true } }
                    delegate: Rectangle {
                        id: fr
                        required property var modelData
                        required property int index
                        readonly property var f: modelData
                        readonly property bool cur: flist.activeFocus && flist.currentIndex === index
                        width: flist.width - 10; height: 34; radius: t.r2
                        color: fm.pressed && f.drill ? Qt.alpha(t.ink, .08) : cur ? Qt.alpha(t.accent, .08) : fh.hovered ? Qt.alpha(t.ink, .035) : "transparent"
                        Behavior on color { ColorAnimation { duration: t.fast } }
                        Rectangle {                                       // share-of-folder bar (treemap in one dimension)
                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: 3; bottomMargin: 3 }
                            width: parent.width * Math.max(0, Math.min(1, fr.f.pct || 0)); radius: t.r1
                            visible: width >= 3
                            color: fr.cur ? Qt.alpha(t.accent, .16) : fh.hovered ? Qt.alpha(t.ink, .09) : Qt.alpha(t.ink, .055)
                            Behavior on width { enabled: !cfg.reduceMotion; NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
                        }
                        Rectangle { visible: fr.cur; width: 4; height: 4; radius: 2; color: t.accent; x: 3; anchors.verticalCenter: parent.verticalCenter }
                        UiIcon { id: fi; x: 12; anchors.verticalCenter: parent.verticalCenter; size: 15
                                 name: fr.f.dir ? "folder" : fr.f.path ? "file" : "layers"; color: fr.f.dir ? t.ink2 : t.ink3 }
                        Text { anchors { left: fi.right; leftMargin: 10; right: pc.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                               text: fr.f.name; color: fr.f.path ? t.ink : t.ink3; elide: Text.ElideMiddle; font.pixelSize: t.fsBody }
                        Text { id: pc; anchors { right: sz.left; rightMargin: 10; verticalCenter: parent.verticalCenter } width: 40; horizontalAlignment: Text.AlignRight
                               text: Math.round((fr.f.pct || 0) * 100) + "%"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 } }
                        Text { id: sz; anchors { right: tail.left; rightMargin: 8; verticalCenter: parent.verticalCenter } width: 64; horizontalAlignment: Text.AlignRight
                               text: fr.f.sizeH; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                        Item {
                            id: tail
                            width: 26; height: 26; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                            UiIcon { anchors.centerIn: parent; visible: !!fr.f.drill; name: "chevron-right"; size: 14; color: fh.hovered || fr.cur ? t.ink2 : t.ink4 }
                            UiIconButton { anchors.centerIn: parent; visible: !fr.f.drill && !!fr.f.path; icon: "folder-open"; tip: "Show in folder"; box: 26; iconSize: 14
                                           opacity: fh.hovered ? 1 : 0; onClicked: care.reveal(fr.f.path) }
                        }
                        HoverHandler { id: fh; cursorShape: fr.f.drill ? Qt.PointingHandCursor : Qt.ArrowCursor }
                        MouseArea { id: fm; anchors.fill: parent; anchors.rightMargin: 34; z: -1
                                    onClicked: { flist.currentIndex = fr.index; if (fr.f.drill) st.open(fr.f.path) } }
                    }
                    // first scan: a big instrument gauge
                    Column {
                        visible: flist.count === 0 && st.scanning
                        anchors.centerIn: parent; spacing: 12
                        UiGauge {
                            width: 132; height: 132; anchors.horizontalCenter: parent.horizontalCenter; live: true
                            value: Math.max(0.01, (st.prog.done || 0) / Math.max(1, st.prog.of || 1))
                            Column {
                                anchors.centerIn: parent; spacing: 0
                                Text { anchors.horizontalCenter: parent.horizontalCenter; color: t.ink; font.family: t.mono; font.pixelSize: 22; font.features: { "tnum": 1 }
                                       text: Math.round((st.prog.done || 0) / Math.max(1, st.prog.of || 1) * 100) + "%" }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: st.prog.bytesH || "0B"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                            }
                        }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(implicitWidth, ex.width - 40); elide: Text.ElideMiddle
                               text: "Measuring " + (st.prog.cur || "your home folder") + " · " + (st.prog.dirs || 0).toLocaleString(Qt.locale(), "f", 0) + " folders"
                               color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall }
                    }
                    UiEmpty {
                        anchors.centerIn: parent
                        visible: flist.count === 0 && !st.scanning
                        icon: "scan-search"
                        text: st.meta.ts ? "Nothing big in here" : "Measure your home folder"
                        hint: st.meta.ts ? "" : "A one-time scan finds the folders and files taking the most space. It runs in the background and is kept for a day."
                        actionText: st.meta.ts ? "" : "Scan now"
                        onAction: st.rescan()
                    }
                }
            }

            // ── side panel: Downloads tidy | large files ──
            SystemPanel {
                Layout.fillHeight: true
                Layout.preferredWidth: Math.round(Math.max(290, Math.min(440, st.width * 0.42)))
                pad: 14
                flash: st.flashing
                Item {
                    anchors.fill: parent
                    UiSegmented {
                        id: sideSeg
                        model: [["downloads", "Downloads", "download"], ["big", st.bigFiles.length ? "Large files · " + st.bigFiles.length : "Large files", "file"]]
                        current: st.side
                        onPicked: (k) => st.side = k
                    }
                    Item {
                        anchors { left: parent.left; right: parent.right; top: sideSeg.bottom; bottom: parent.bottom; topMargin: 14 }
                        SystemDownloads { anchors.fill: parent; visible: st.side === "downloads"; active: st.active && st.side === "downloads" }

                        Item {
                            anchors.fill: parent
                            visible: st.side === "big"
                            Text { id: bigHint; width: parent.width; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall
                                   text: "Files over 200 MB in your home folder (from the last scan). Trash moves them to the trash — nothing is deleted." }
                            ListView {
                                id: blist
                                anchors { left: parent.left; right: parent.right; top: bigHint.bottom; bottom: parent.bottom; topMargin: 10 }
                                clip: true; boundsBehavior: Flickable.StopAtBounds
                                model: st.bigFiles
                                C.ScrollBar.vertical: UiScrollBar {}
                                delegate: Rectangle {
                                    id: br
                                    required property var modelData
                                    readonly property var b: modelData
                                    readonly property bool hot: brh.hovered || tb.armed
                                    width: blist.width - 10; height: 44; radius: t.r2
                                    color: brh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                                    HoverHandler { id: brh }
                                    Column {
                                        anchors { left: parent.left; leftMargin: 8; right: bsz.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                        spacing: 2
                                        Text { width: parent.width; text: br.b.name; color: t.ink; elide: Text.ElideMiddle; font.pixelSize: t.fsBody }
                                        Text { width: parent.width; text: br.b.dir; color: t.ink3; elide: Text.ElideMiddle; font.family: t.mono; font.pixelSize: t.fsMicro }
                                    }
                                    Text { id: bsz; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                           text: br.b.sizeH; color: br.b.size > 2147483648 ? t.warning : t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall
                                           opacity: br.hot ? 0 : 1 }
                                    Rectangle {                           // actions over the size on hover (opaque backing, no reflow)
                                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                        width: acts.width + 8; height: 32; radius: t.r2
                                        color: Qt.tint(t.surface, Qt.alpha(t.ink, .07))
                                        opacity: br.hot ? 1 : 0; enabled: br.hot
                                        Behavior on opacity { NumberAnimation { duration: t.fast } }
                                        Row {
                                            id: acts; anchors.centerIn: parent; spacing: 4
                                            UiIconButton { icon: "folder-open"; tip: "Show in folder"; box: 28; iconSize: 14; onClicked: care.reveal(br.b.path) }
                                            UiButton { id: tb; size: "sm"; variant: "danger"; icon: "trash-2"; text: "Trash"; confirm: true; onClicked: care.trashFile(br.b.path) }
                                        }
                                    }
                                }
                                UiEmpty { anchors.centerIn: parent; visible: blist.count === 0
                                          icon: st.scanning ? "loader-circle" : st.meta.ts ? "circle-check" : "scan-search"
                                          text: st.scanning ? "Scanning…" : st.meta.ts ? "No files over 200 MB" : "Appears after the scan" }
                            }
                        }
                    }
                }
            }
        }
    }
}
