// System → Cleanup: total reclaimable as a big readout, then one row per thing (size readout, plain-words note, one action).
// Root actions open kitty with the exact command (the user approves there); local deletes need a second click.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "SystemSync.js" as MS

Item {
    id: cc
    property bool active: false
    property var d: ({})
    property bool scanning: false
    readonly property var items: d.items || []
    readonly property real maxSize: Math.max(1, ...items.map(x => x.size || 0))
    readonly property int todo: items.filter(x => x.act && x.kind !== "open" && (x.size || 0) > 0).length
    readonly property var icons: ({pacman: "package", yay: "hammer", paru: "hammer", uv: "code", orphans: "package-x", cache: "folder",
                                   trash: "trash-2", journal: "file-text", backups: "archive", thumbs: "image"})
    function load(json) { const x = JSON.parse(json); scanning = !!x.scanning; if (x.items) d = x }
    function rescan() { scanning = true; care.cleanupAsync(true) }
    function focusMain() { list.forceActiveFocus() }
    onActiveChanged: if (active) { scanning = true; care.cleanupAsync(false) }
    Component.onCompleted: { const j = care.cleanupCached(); if (j !== "{}") d = JSON.parse(j) }
    Connections { target: care; function onCleanupReady(json) { cc.load(json) } }

    ColumnLayout {
        anchors.fill: parent
        spacing: 16

        // ── reclaimable readout ──
        SystemPanel {
            Layout.fillWidth: true; Layout.preferredHeight: 96
            live: cc.scanning
            pad: 18
            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: 18
                Row {
                    spacing: 4; anchors.verticalCenter: parent.verticalCenter
                    Text { id: big; text: cc.d.totalH ? MS.num(cc.d.totalH)[0] : "—"; color: t.ink; font.family: t.mono; font.pixelSize: 40; font.weight: Font.Light; font.features: { "tnum": 1 } }
                    Text { text: cc.d.totalH ? MS.num(cc.d.totalH)[1] : ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsTitle; anchors.baseline: big.baseline }
                }
                Rectangle { width: 1; height: 44; color: t.line; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Row {
                        spacing: 8
                        Item {
                            visible: cc.scanning; width: 8; height: 8; anchors.verticalCenter: parent.verticalCenter
                            Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: Qt.alpha(t.accent, .22) }
                            Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: t.accent }
                        }
                        Text { text: cc.scanning ? "Measuring caches, orphans and logs…" : "Reclaimable"; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium }
                    }
                    Text { text: "Root actions open kitty with the exact command — you approve there."
                           color: t.ink3; font.pixelSize: t.fsSmall; width: Math.min(implicitWidth, cc.width - 340); elide: Text.ElideRight }
                }
            }
            Column {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 4
                visible: cc.width > 760 && !!cc.d.items
                Text { anchors.right: parent.right; text: cc.todo + (cc.todo === 1 ? " thing to clean" : " things to clean"); color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                Text { anchors.right: parent.right; text: cc.d.ts ? "measured " + Qt.formatTime(new Date(cc.d.ts * 1000), "HH:mm") : ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
            }
        }

        ListView {
            id: list
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; boundsBehavior: Flickable.StopAtBounds; pixelAligned: true
            model: cc.items.length                                    // count model: rows stay put across rescans, values update in place
            C.ScrollBar.vertical: UiScrollBar {}
            delegate: Rectangle {
                id: row
                required property int index
                readonly property var it: cc.items[index] || ({})
                readonly property bool counted: !it.overlap && it.act && it.kind !== "open"
                width: list.width - 10; height: Math.max(68, body.implicitHeight + 24); radius: t.r2
                color: rh.hovered ? Qt.alpha(t.ink, .035) : "transparent"
                Behavior on color { ColorAnimation { duration: t.fast } }
                HoverHandler { id: rh }
                Rectangle { visible: row.index > 0; anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 12; rightMargin: 12 } height: 1; color: t.line }

                Rectangle {
                    id: ic
                    width: 32; height: 32; radius: t.r2; color: Qt.alpha(t.ink, .05)
                    anchors { left: parent.left; leftMargin: 12; top: parent.top; topMargin: 14 }
                    UiIcon { anchors.centerIn: parent; name: cc.icons[row.it.id] || "brush-cleaning"; size: 16; color: (row.it.size || 0) > 0 && row.it.act ? t.ink2 : t.ink3 }
                }
                Column {
                    id: body
                    anchors { left: ic.right; leftMargin: 14; right: sizeBox.left; rightMargin: 20; top: parent.top; topMargin: 12 }
                    spacing: 5
                    Row {
                        spacing: 8
                        Text { text: row.it.title; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium }
                        UiBadge { visible: !!row.it.overlap; text: "overlaps"; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Text { width: parent.width; text: { const d = (row.it.subs || []).length ? String(row.it.desc || "").split(" — ")[0] : String(row.it.desc || "")
                                   return d.charAt(0).toUpperCase() + d.slice(1) }
                           color: t.ink3; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                           font.pixelSize: t.fsSmall; lineHeight: 1.25 }
                    Flow {
                        width: parent.width; spacing: 6
                        visible: !!row.it.hint || (row.it.subs || []).length > 0 || (row.it.kind === "term" && !!row.it.cmd && !!row.it.act)
                        Rectangle {                                       // copyable install hint
                            visible: !!row.it.hint
                            height: 22; width: hr.implicitWidth + 16; radius: t.r1
                            color: hm.pressed ? Qt.alpha(t.warning, .22) : hh.hovered ? Qt.alpha(t.warning, .16) : Qt.alpha(t.warning, .10)
                            Row { id: hr; anchors.centerIn: parent; spacing: 6
                                  UiIcon { name: "copy"; size: 12; color: t.warning; anchors.verticalCenter: parent.verticalCenter }
                                  Text { text: row.it.hint || ""; color: t.warning; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter } }
                            HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
                            MouseArea { id: hm; anchors.fill: parent; onClicked: { sys.copy(row.it.hint); win.say("Copied — paste it in a terminal") } }
                        }
                        Repeater {
                            model: (row.it.subs || []).slice(0, 6)
                            Rectangle {
                                id: chip
                                required property var modelData
                                height: 22; width: ct.implicitWidth + 16; radius: t.r1
                                color: cm.pressed ? Qt.alpha(t.ink, .12) : ch.hovered ? Qt.alpha(t.ink, .09) : Qt.alpha(t.ink, .05)
                                Behavior on color { ColorAnimation { duration: t.fast } }
                                Text { id: ct; anchors.centerIn: parent; color: ch.hovered ? t.ink : t.ink2; font.family: t.mono; font.pixelSize: t.fsMicro
                                       text: chip.modelData.name + "  " + chip.modelData.sizeH }
                                HoverHandler { id: ch; cursorShape: Qt.PointingHandCursor }
                                MouseArea { id: cm; anchors.fill: parent; onClicked: care.openPath(chip.modelData.path) }
                                UiTooltip { target: chip; text: "Open " + chip.modelData.path.replace(/^\/home\/[^/]+/, "~"); shown: ch.hovered }
                            }
                        }
                        Text {
                            visible: row.it.kind === "term" && !!row.it.cmd && !!row.it.act && !row.it.hint
                            height: 22; verticalAlignment: Text.AlignVCenter
                            width: Math.min(implicitWidth, body.width)
                            text: "$ " + (row.it.cmd || ""); color: t.ink3; elide: Text.ElideRight; font.family: t.mono; font.pixelSize: t.fsMicro
                        }
                    }
                }
                // size readout + relative meter
                Column {
                    id: sizeBox
                    width: 96; spacing: 6
                    anchors { right: actBox.left; rightMargin: 16; top: parent.top; topMargin: 14 }
                    Text { anchors.right: parent.right; text: row.it.sizeH || "0B"
                           color: (row.it.size || 0) > 1073741824 ? t.warning : (row.it.size || 0) > 0 ? t.ink : t.ink3
                           font.family: t.mono; font.pixelSize: 16; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                    UiSegMeter { width: parent.width; cells: 12; cellH: 4; pct: (row.it.size || 0) / cc.maxSize * 100
                                 tone: (row.it.size || 0) > 1073741824 ? t.warning : t.ink3 }
                }
                Item {
                    id: actBox
                    width: 132; height: 32
                    anchors { right: parent.right; rightMargin: 10; top: parent.top; topMargin: 14 }
                    UiButton {
                        visible: !!row.it.act
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        size: "sm"
                        text: (row.it.act || "").charAt(0).toUpperCase() + (row.it.act || "").slice(1)
                        icon: row.it.kind === "term" ? "square-terminal" : row.it.kind === "open" ? "folder-open" : "trash-2"
                        variant: row.it.confirm ? "danger" : "secondary"
                        confirm: !!row.it.confirm
                        onClicked: { care.cleanAction(row.it.id); if (row.it.kind === "run") cc.scanning = true }
                    }
                    Row {
                        visible: !row.it.act
                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        UiIcon { name: "check"; size: 14; color: t.success; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Nothing to do"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                    }
                }
            }
            Column {
                visible: list.count === 0
                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 8 }
                spacing: 1
                Repeater {
                    model: 5
                    Item {
                        width: parent.width; height: 68
                        UiSkeleton { x: 12; y: 16; width: 32; height: 32; radius: t.r2 }
                        UiSkeleton { x: 58; y: 18; width: 180; height: 12 }
                        UiSkeleton { x: 58; y: 38; width: Math.min(420, parent.width - 320); height: 10 }
                        UiSkeleton { anchors { right: parent.right; rightMargin: 160 } y: 18; width: 64; height: 14 }
                    }
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: cc.items.some(x => x.overlap)
            text: "Rows marked “overlaps” share space with other rows, so they aren’t added to the total."
            color: t.ink3; font.pixelSize: t.fsSmall; elide: Text.ElideRight
        }
    }
}
