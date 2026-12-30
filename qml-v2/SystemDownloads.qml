// System → Storage → Downloads tidy: by type, old files, duplicates; sort into folders (preview → confirm → undo),
// trash old installers/archives (preview → two-click confirm). Never deletes: everything goes to the trash.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C

Item {
    id: dl
    property bool active: false
    property var d: ({})
    property var plan: ({kind: "", items: []})
    property bool busy: false
    property bool planning: false
    property string view: "types"                             // types | dups
    readonly property bool previewing: plan.kind !== ""
    readonly property real maxSize: Math.max(1, ...((d.groups || []).map(x => x.size)))
    readonly property var icons: ({Images: "image", PDFs: "file-text", Documents: "file-text", Archives: "file-archive", Installers: "package",
                                   Audio: "music", Video: "video", Code: "code", Other: "file"})
    readonly property var dupRows: {
        const out = []
        for (const g of (d.dups || [])) for (const e of g.extra) out.push({path: e.path, name: e.name, keep: g.keepName, sizeH: g.sizeH})
        return out
    }
    function reanalyse() { busy = true; care.downloadsAsync(true) }
    onActiveChanged: if (active) { busy = true; care.downloadsAsync(false) }
    Connections {
        target: care
        function onDownloadsReady(json) { dl.d = JSON.parse(json); dl.busy = false }
        function onDownloadsPlan(json) { dl.plan = JSON.parse(json); dl.busy = false; dl.planning = false }
    }

    // ── normal mode ──
    ColumnLayout {
        anchors.fill: parent
        visible: !dl.previewing
        spacing: 10

        Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; lineHeight: 1.3
            text: dl.d.ok === false ? "No ~/Downloads folder"
                : !dl.d.ts ? "Analysing ~/Downloads…"
                : (dl.d.folderSizeH || "") + " in folder · " + dl.d.total + " loose files (" + dl.d.totalSizeH + ") · " + dl.d.old + " older than 30 days"
        }
        Item {                                                    // list switch: text tabs with an accent underline
            Layout.fillWidth: true; Layout.preferredHeight: 30
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: t.line }
            Row {
                anchors { left: parent.left; bottom: parent.bottom }
                spacing: 18
                Repeater {
                    model: [["types", "By type"], ["dups", "Duplicates · " + (dl.d.dupCount || 0)]]
                    Item {
                        id: tb
                        required property var modelData
                        readonly property bool on: dl.view === modelData[0]
                        width: tl.implicitWidth; height: 30
                        Text { id: tl; anchors.verticalCenter: parent.verticalCenter; text: tb.modelData[1]
                               color: tb.on ? t.ink : th.hovered ? t.ink2 : t.ink3; font.pixelSize: t.fsBody; font.weight: tb.on ? Font.Medium : Font.Normal
                               font.features: { "tnum": 1 } }
                        Rectangle { visible: tb.on; anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 2; radius: 1; color: t.accent }
                        HoverHandler { id: th; cursorShape: Qt.PointingHandCursor }
                        MouseArea { anchors.fill: parent; onClicked: dl.view = tb.modelData[0] }
                    }
                }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: -2 }
                spacing: 2
                UiIconButton { icon: "refresh-cw"; tip: "Analyse ~/Downloads again"; box: 26; iconSize: 14; onClicked: dl.reanalyse() }
                UiIconButton { icon: "folder-open"; tip: "Open ~/Downloads"; box: 26; iconSize: 14; onClicked: care.openPath("~/Downloads") }
            }
        }

        ListView {                                                // by type
            id: tlist
            visible: dl.view === "types"
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; boundsBehavior: Flickable.StopAtBounds; interactive: contentHeight > height
            model: (dl.d.groups || []).length
            C.ScrollBar.vertical: UiScrollBar {}
            delegate: Item {
                id: tr
                required property int index
                readonly property var g: (dl.d.groups || [])[index] || ({})
                width: tlist.width - 10; height: 30
                UiIcon { x: 4; anchors.verticalCenter: parent.verticalCenter; name: dl.icons[tr.g.type] || "file"; size: 14; color: t.ink3 }
                Text { x: 28; width: 86; anchors.verticalCenter: parent.verticalCenter; text: tr.g.type || ""; color: t.ink; font.pixelSize: t.fsBody; elide: Text.ElideRight }
                Text { x: 114; width: 36; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; text: tr.g.count ?? ""
                       color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                UiSegMeter { x: 162; width: Math.max(20, parent.width - 162 - 72); anchors.verticalCenter: parent.verticalCenter
                             cells: 16; cellH: 5; pct: (tr.g.size || 0) / dl.maxSize * 100; tone: t.ink2 }
                Text { anchors { right: parent.right; verticalCenter: parent.verticalCenter } width: 62; horizontalAlignment: Text.AlignRight
                       text: tr.g.sizeH || ""; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
            }
            UiEmpty { anchors.centerIn: parent; visible: tlist.count === 0 && !!dl.d.ts; icon: "folder-check"; text: "No loose files in Downloads" }
        }
        ListView {                                                // duplicates
            id: dlist
            visible: dl.view === "dups"
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; boundsBehavior: Flickable.StopAtBounds
            model: dl.dupRows
            C.ScrollBar.vertical: UiScrollBar {}
            header: Text { width: dlist.width; bottomPadding: 6; visible: (dl.d.dupCount || 0) > 0; height: visible ? implicitHeight : 0
                           color: t.ink3; font.pixelSize: t.fsSmall; text: (dl.d.dupWasteH || "") + " in extra copies · the oldest copy is kept" }
            delegate: Rectangle {
                id: dr
                required property var modelData
                width: dlist.width - 10; height: 40; radius: t.r2
                color: drh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                HoverHandler { id: drh }
                Column {
                    anchors { left: parent.left; leftMargin: 8; right: dsz.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 2
                    Text { width: parent.width; text: dr.modelData.name; color: t.ink; elide: Text.ElideMiddle; font.pixelSize: t.fsBody }
                    Text { width: parent.width; text: "same as " + dr.modelData.keep; color: t.ink3; elide: Text.ElideMiddle; font.family: t.mono; font.pixelSize: t.fsMicro }
                }
                Text { id: dsz; anchors { right: dtb.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                       text: dr.modelData.sizeH; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall }
                UiButton { id: dtb; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                           size: "sm"; variant: "danger"; text: "Trash"; icon: "trash-2"; confirm: true
                           opacity: drh.hovered || armed ? 1 : 0; enabled: opacity > 0
                           Behavior on opacity { NumberAnimation { duration: t.fast } }
                           onClicked: care.trashFile(dr.modelData.path) }
            }
            UiEmpty { anchors.centerIn: parent; visible: dlist.count === 0; icon: dl.busy ? "loader-circle" : "copy-check"
                      text: dl.busy ? "Comparing files…" : "No duplicates" }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            UiButton { size: "sm"; icon: "folder-input"; text: "Sort into folders"; visible: (dl.d.total || 0) > 0; busy: dl.planning && dl.active
                       onClicked: { dl.planning = true; care.planAsync("sort") } }
            UiButton { size: "sm"; icon: "trash-2"; text: "Old installers · " + (dl.d.oldInstallers || 0) + (dl.width > 340 ? " · " + (dl.d.oldInstallersH || "0B") : "")
                       visible: (dl.d.oldInstallers || 0) > 0; onClicked: { dl.planning = true; care.planAsync("old") } }
            UiButton { size: "sm"; variant: "ghost"; icon: "undo-2"; text: "Undo last sort (" + (dl.d.undoCount || 0) + ")"; visible: (dl.d.undo || 0) > 0
                       onClicked: care.undoSort() }
        }
    }

    // ── preview mode ──
    ColumnLayout {
        anchors.fill: parent
        visible: dl.previewing
        spacing: 8
        Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium
            text: dl.plan.kind === "sort" ? "Move " + dl.plan.count + " files (" + dl.plan.sizeH + ") into ~/Downloads/‹type›/"
                                          : "Trash " + dl.plan.count + " old installers & archives (" + dl.plan.sizeH + ")"
        }
        Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall; lineHeight: 1.3
               text: dl.plan.kind === "sort" ? "Preview — nothing is overwritten; name clashes get a (1) suffix. You can undo it afterwards."
                                             : "Preview — untouched for 30+ days. They go to the trash, not deleted, so you can restore them." }
        ListView {
            id: plv
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; boundsBehavior: Flickable.StopAtBounds
            model: dl.plan.items || []
            C.ScrollBar.vertical: UiScrollBar {}
            delegate: Item {
                id: pi
                required property var modelData
                width: plv.width - 10; height: 28
                Text { anchors { left: parent.left; leftMargin: 4; right: pto.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                       text: pi.modelData.name; color: t.ink2; elide: Text.ElideMiddle; font.pixelSize: t.fsBody }
                Text { id: pto; anchors { right: psz.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                       text: dl.plan.kind === "sort" ? "→ " + pi.modelData.to + "/" : pi.modelData.age + " d old"
                       color: t.ink; font.family: t.mono; font.pixelSize: t.fsSmall }
                Text { id: psz; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                       width: 58; horizontalAlignment: Text.AlignRight; text: pi.modelData.sizeH; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall }
            }
        }
        Row {
            spacing: 8
            UiButton { icon: dl.plan.kind === "sort" ? "folder-input" : "trash-2"
                       text: dl.plan.kind === "sort" ? "Move " + dl.plan.count + " files" : "Trash " + dl.plan.count + " files"
                       variant: dl.plan.kind === "sort" ? "primary" : "danger"; confirm: dl.plan.kind === "old"
                       busy: dl.planning && dl.active; enabled: (dl.plan.count || 0) > 0
                       onClicked: { dl.planning = true; care.applyPlan() } }
            UiButton { text: "Cancel"; variant: "ghost"; onClicked: care.cancelPlan() }
        }
    }
}
