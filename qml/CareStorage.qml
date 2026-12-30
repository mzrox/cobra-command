// System → Storage: disks per mount, biggest-folders explorer for $HOME (background scan, cached 24 h),
// files over 200 MB, and the Downloads tidy panel.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

Item {
    id: cs
    property bool active: false
    property bool tidyFocus: false
    signal tidySeen()
    property var mounts: []
    property var meta: ({})
    property var prog: ({})
    property bool scanning: false
    property var cur: ({items: []})
    function g(cp) { return String.fromCodePoint(cp) }
    function open(path) { cur = JSON.parse(care.folder(path)); flist.positionViewAtBeginning() }
    onActiveChanged: if (active) { care.mountsAsync(); scanning = !meta.ts; care.scanAsync(false) }
    Connections {
        target: care
        function onMountsReady(json) { cs.mounts = JSON.parse(json) }
        function onScanProgress(json) { cs.prog = JSON.parse(json); cs.scanning = true }
        function onScanReady(json) {
            const m = JSON.parse(json)
            cs.scanning = false
            if (m.cancelled) return
            const first = !cs.meta.ts || cs.meta.ts !== m.ts
            cs.meta = m
            if (first || !cs.cur.ok) cs.open(cs.cur.ok ? cs.cur.path : "")
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 14

        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 13
            spacing: 14

            Panel {                                                  // disks
                Layout.fillWidth: true; Layout.preferredHeight: 66 + Math.max(1, cs.mounts.length) * 52
                label: "DISKS"; glyph: cs.g(0xF02CA); count: cs.mounts.length
                Column {
                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 10
                    Repeater {
                        model: cs.mounts.length
                        Item {
                            required property int index
                            readonly property var m: cs.mounts[index] || ({})
                            width: parent.width; height: 44
                            Meter { width: parent.width; label: (m.mount || "") + "   " + (m.fs || "") + "  ·  " + (m.free || "") + " free"
                                    value: (m.used || "") + " / " + (m.total || ""); pct: m.pct || 0 }
                            Text { anchors { left: parent.left; bottom: parent.bottom; bottomMargin: -2 } visible: !!m.covers
                                   text: "also " + (m.covers || ""); color: c.faint; font.family: c.mono; font.pixelSize: 10 }
                        }
                    }
                }
            }

            Panel {                                                  // biggest folders
                Layout.fillWidth: true; Layout.fillHeight: true
                label: "BIGGEST FOLDERS"; glyph: cs.g(0xF07AE)
                action: cs.scanning ? "stop" : "RESCAN"
                actionTip: cs.scanning ? "Stop the scan" : (cs.meta.ts ? "Scanned " + new Date(cs.meta.ts * 1000).toLocaleTimeString(Qt.locale(), "HH:mm") + " — scan again" : "Scan")
                onActionClicked: if (cs.scanning) care.cancelScan(); else { cs.scanning = true; cs.prog = ({}); care.scanAsync(true) }
                Item {
                    anchors.fill: parent
                    Row {                                            // breadcrumb
                        id: crumb
                        x: 6; height: 30; spacing: 8
                        Btn { visible: !!cs.cur.parent; height: 26; fontSize: 11; glyph: cs.g(0xF004D); text: "up"
                              anchors.verticalCenter: parent.verticalCenter; onClicked: cs.open(cs.cur.parent) }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: cs.cur.label || "~"; color: c.ice; font.family: c.mono; font.pixelSize: 13
                               elide: Text.ElideMiddle; width: Math.min(implicitWidth, crumb.parent.width - 240) }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: cs.cur.sizeH || ""; color: c.cyan; font.family: c.mono; font.pixelSize: 12 }
                    }
                    Btn { anchors { right: parent.right; rightMargin: 4; verticalCenter: crumb.verticalCenter } visible: !!cs.cur.ok
                          height: 26; fontSize: 11; glyph: cs.g(0xF0770); text: "open"; onClicked: care.openPath(cs.cur.path) }
                    Column {                                         // scan progress
                        id: progBox
                        visible: cs.scanning
                        anchors { left: parent.left; right: parent.right; top: crumb.bottom; topMargin: 8; leftMargin: 8; rightMargin: 8 }
                        height: visible ? 40 : 0
                        spacing: 6
                        Text { width: parent.width; elide: Text.ElideMiddle; color: c.cyan; font.family: c.mono; font.pixelSize: 11
                               text: "scanning " + (cs.prog.cur || "~") + "   ·   " + (cs.prog.dirs || 0).toLocaleString(Qt.locale(), "f", 0) + " folders   ·   " + (cs.prog.bytesH || "0B") }
                        Rectangle {
                            width: parent.width; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.05)
                            Rectangle { height: parent.height; radius: 2; color: c.cyan
                                        width: parent.width * Math.min(1, (cs.prog.done || 0) / Math.max(1, cs.prog.of || 1))
                                        Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } } }
                        }
                    }
                    ListView {
                        id: flist
                        anchors { left: parent.left; right: parent.right; top: progBox.visible ? progBox.bottom : crumb.bottom; bottom: parent.bottom; topMargin: 8 }
                        clip: true; spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                        ScrollBar.vertical: ThinBar {}
                        model: cs.cur.items || []
                        delegate: Rectangle {
                            id: fr
                            required property var modelData
                            readonly property var f: modelData
                            width: flist.width - (flist.ScrollBar.vertical.visible ? 12 : 0); height: 34; radius: 8
                            color: fma.pressed && f.drill ? Qt.rgba(1, 1, 1, 0.08) : fma_hh.hovered || oma_hh.hovered ? c.raised : "transparent"
                            scale: fma.pressed && f.drill ? 0.99 : 1
                            Behavior on color { ColorAnimation { duration: 100 } }
                            Behavior on scale { NumberAnimation { duration: 80 } }
                            Rectangle {                              // size bar behind the row
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                width: parent.width * Math.max(0.004, fr.f.pct); radius: Math.min(8, width / 2)
                                visible: width >= 4                      // no stray slivers for tiny folders
                                color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], fma_hh.hovered ? 0.14 : 0.08)
                                Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                            }
                            Text { id: fg; x: 12; anchors.verticalCenter: parent.verticalCenter
                                   text: fr.f.dir ? cs.g(0xF024B) : fr.f.path ? cs.g(0xF0214) : cs.g(0xF01D8)
                                   color: fr.f.dir ? c.cyan : c.muted; font.family: c.mono; font.pixelSize: 14 }
                            Text { anchors { left: fg.right; leftMargin: 10; right: sz.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                                   text: fr.f.name; color: fr.f.path ? c.ice : c.muted; elide: Text.ElideMiddle; font.family: c.sans; font.pixelSize: 13 }
                            Text { id: sz; anchors { right: ob.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                   text: fr.f.sizeH; color: c.soft; font.family: c.mono; font.pixelSize: 12; width: 64; horizontalAlignment: Text.AlignRight }
                            Text { id: ob; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                   width: 20; horizontalAlignment: Text.AlignHCenter
                                   text: fr.f.drill ? cs.g(0xF0142) : fr.f.path ? cs.g(0xF03CC) : ""
                                   color: oma_hh.hovered ? c.cyan : fma_hh.hovered ? c.soft : c.faint; font.family: c.mono; font.pixelSize: 14
                                   Behavior on color { ColorAnimation { duration: 100 } }
                                   HoverHandler { id: oma_hh }
                                   MouseArea { id: oma; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; enabled: !!fr.f.path && !fr.f.drill
                                               cursorShape: Qt.PointingHandCursor; onClicked: care.reveal(fr.f.path) } }
                            HoverHandler { id: fma_hh }
                            MouseArea { id: fma; anchors.fill: parent; anchors.rightMargin: 34; hoverEnabled: true
                                        cursorShape: fr.f.drill ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: if (fr.f.drill) cs.open(fr.f.path) }
                        }
                        Empty { visible: flist.count === 0 && !cs.scanning; text: cs.meta.ts ? "nothing big in here" : "press RESCAN to measure your home folder" }
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 11
            spacing: 14

            CareDownloads {
                Layout.fillWidth: true; Layout.fillHeight: true
                active: cs.active
                focusMe: cs.tidyFocus
                onSeen: cs.tidySeen()
            }

            Panel {                                                  // big files
                Layout.fillWidth: true; Layout.preferredHeight: 220
                label: "FILES OVER 200 MB"; glyph: cs.g(0xF0214); count: (cs.meta.bigFiles || []).length
                ListView {
                    id: blist
                    anchors.fill: parent
                    clip: true; spacing: 1
                    boundsBehavior: Flickable.StopAtBounds
                    flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                    ScrollBar.vertical: ThinBar {}
                    model: cs.meta.bigFiles || []
                    delegate: Rectangle {
                        id: br
                        required property var modelData
                        readonly property var b: modelData
                        readonly property bool hot: bma_hh.hovered || rv.hovered || tb.hovered || tb.armed
                        width: blist.width - (blist.ScrollBar.vertical.visible ? 12 : 0); height: 40; radius: 8
                        color: hot ? c.raised : "transparent"
                        Behavior on color { ColorAnimation { duration: 100 } }
                        HoverHandler { id: bma_hh }
                        MouseArea { id: bma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                        Column {
                            anchors { left: parent.left; leftMargin: 10; right: bsz.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 1
                            Text { width: parent.width; text: br.b.name; color: c.ice; elide: Text.ElideMiddle; font.family: c.sans; font.pixelSize: 12 }
                            Text { width: parent.width; text: br.b.dir; color: c.faint; elide: Text.ElideMiddle; font.family: c.mono; font.pixelSize: 10 }
                        }
                        Text { id: bsz; anchors { right: btns.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                               text: br.b.sizeH; color: br.b.size > 2147483648 ? c.amber : c.soft; font.family: c.mono; font.pixelSize: 12 }
                        Row {
                            id: btns
                            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            spacing: 4
                            opacity: br.hot ? 1 : 0.0
                            visible: opacity > 0
                            Behavior on opacity { NumberAnimation { duration: 110 } }
                            Btn { id: rv; height: 26; fontSize: 10; glyph: cs.g(0xF0770); text: ""; implicitWidth: 30
                                  onClicked: care.reveal(br.b.path) }
                            Btn { id: tb; height: 26; fontSize: 10; glyph: cs.g(0xF0A7A); text: "trash"; danger: true; confirm: true
                                  onClicked: care.trashFile(br.b.path) }
                        }
                    }
                    Empty { visible: blist.count === 0; text: cs.scanning ? "scanning…" : cs.meta.ts ? "no files over 200 MB ✓" : "appears after the scan" }
                }
            }
        }
    }
}
