// System → Storage → Downloads tidy: types, old files, duplicates; sort into folders (preview → confirm → undo),
// trash old installers/archives (preview → two-click confirm). Never deletes: everything goes to the trash.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

Panel {
    id: cd
    property bool active: false
    property bool focusMe: false
    signal seen()
    property var d: ({})
    property var plan: ({kind: "", items: []})
    property bool busy: false
    property string view: "types"                    // types | dups
    function g(cp) { return String.fromCodePoint(cp) }
    readonly property real maxSize: Math.max(1, ...((d.groups || []).map(x => x.size)))
    readonly property var glyphs: ({Images: 0xF02E9, PDFs: 0xF0226, Documents: 0xF0219, Archives: 0xF05C4, Installers: 0xF01DA,
                                    Audio: 0xF075A, Video: 0xF0567, Code: 0xF0169, Other: 0xF0214})
    onActiveChanged: if (active) { busy = true; care.downloadsAsync(false) }
    onFocusMeChanged: if (focusMe) { pulse.restart(); cd.seen() }
    Component.onCompleted: if (focusMe) { pulse.restart(); cd.seen() }
    Connections {
        target: care
        function onDownloadsReady(json) { cd.d = JSON.parse(json); cd.busy = false }
        function onDownloadsPlan(json) { cd.plan = JSON.parse(json); cd.busy = false }
    }
    SequentialAnimation {                            // "tidy downloads" from the launcher: a brief accent flash
        id: pulse
        ColorAnimation { target: cd; property: "border.color"; to: c.cyan; duration: 220 }
        PauseAnimation { duration: 600 }
        ColorAnimation { target: cd; property: "border.color"; to: c.line; duration: 500 }
    }

    label: "DOWNLOADS TIDY"; glyph: g(0xF024D); count: d.total ?? -1
    action: plan.kind !== "" ? "" : "↻"; actionTip: "Analyse ~/Downloads again"
    onActionClicked: { busy = true; care.downloadsAsync(true) }

    // ── normal mode ─────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6
        visible: cd.plan.kind === ""
        spacing: 8
        Text {
            Layout.fillWidth: true; elide: Text.ElideRight; color: c.soft; font.family: c.mono; font.pixelSize: 11
            text: cd.d.ok === false ? "no ~/Downloads folder"
                : !cd.d.ts ? "analysing ~/Downloads…"
                : (cd.d.folderSizeH || "") + " in folder  ·  " + cd.d.total + " loose files (" + cd.d.totalSizeH + ")  ·  " + cd.d.old + " older than 30 days"
        }
        Row {
            spacing: 4
            Repeater {
                model: [["types", "BY TYPE"], ["dups", "DUPLICATES · " + (cd.d.dupCount || 0)]]
                Rectangle {
                    id: vt
                    required property var modelData
                    readonly property bool on: cd.view === modelData[0]
                    width: vtt.implicitWidth + 20; height: 24; radius: 12
                    color: on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.14) : vma_hh.hovered ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
                    border.width: 1; border.color: on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.4) : "transparent"
                    scale: vma.pressed ? 0.95 : 1
                    Behavior on color { ColorAnimation { duration: 70 } }
                    Behavior on scale { NumberAnimation { duration: 90 } }
                    Text { id: vtt; anchors.centerIn: parent; text: vt.modelData[1]; color: vt.on ? c.cyan : c.muted; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 1.5 }
                    HoverHandler { id: vma_hh }
                    MouseArea { id: vma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cd.view = vt.modelData[0] }
                }
            }
        }
        ListView {                                       // types
            id: tlist
            visible: cd.view === "types"
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; spacing: 2; interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            model: cd.d.groups || []
            ScrollBar.vertical: ThinBar {}
            delegate: Item {
                id: tr
                required property var modelData
                width: tlist.width - (tlist.ScrollBar.vertical.visible ? 12 : 0); height: 28
                Text { id: tg; x: 4; anchors.verticalCenter: parent.verticalCenter; text: cd.g(cd.glyphs[tr.modelData.type] || 0xF0214)
                       color: c.cyan; font.family: c.mono; font.pixelSize: 13 }
                Text { x: 26; width: 92; anchors.verticalCenter: parent.verticalCenter; text: tr.modelData.type; color: c.ice; font.family: c.sans; font.pixelSize: 12 }
                Text { x: 118; width: 44; anchors.verticalCenter: parent.verticalCenter; text: tr.modelData.count; color: c.muted; font.family: c.mono; font.pixelSize: 11
                       horizontalAlignment: Text.AlignRight }
                Rectangle {
                    x: 172; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 172 - 70; height: 5; radius: 2.5; color: Qt.rgba(1, 1, 1, 0.05)
                    Rectangle { width: parent.width * Math.max(0.01, tr.modelData.size / cd.maxSize); height: parent.height; radius: 2.5
                                color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.75)
                                Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } } }
                }
                Text { anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                       text: tr.modelData.sizeH; color: c.soft; font.family: c.mono; font.pixelSize: 11 }
            }
        }
        ListView {                                       // duplicates
            id: dlist
            visible: cd.view === "dups"
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
            ScrollBar.vertical: ThinBar {}
            header: Text { width: dlist.width; bottomPadding: 6; visible: (cd.d.dupCount || 0) > 0; color: c.muted; font.family: c.mono; font.pixelSize: 10
                           text: cd.d.dupWasteH + " in extra copies · the oldest copy is kept" }
            model: {
                const out = []
                for (const g of (cd.d.dups || [])) for (const e of g.extra) out.push({path: e.path, name: e.name, keep: g.keepName, sizeH: g.sizeH})
                return out
            }
            delegate: Rectangle {
                id: dr
                required property var modelData
                readonly property bool hot: drm_hh.hovered || dtb.hovered || dtb.armed
                width: dlist.width - (dlist.ScrollBar.vertical.visible ? 12 : 0); height: 38; radius: 8
                color: hot ? c.raised : "transparent"
                Behavior on color { ColorAnimation { duration: 100 } }
                HoverHandler { id: drm_hh }
                MouseArea { id: drm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                Column {
                    anchors { left: parent.left; leftMargin: 8; right: dsz.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    Text { width: parent.width; text: dr.modelData.name; color: c.ice; elide: Text.ElideMiddle; font.family: c.sans; font.pixelSize: 12 }
                    Text { width: parent.width; text: "same as " + dr.modelData.keep; color: c.faint; elide: Text.ElideMiddle; font.family: c.mono; font.pixelSize: 10 }
                }
                Text { id: dsz; anchors { right: dtb.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                       text: dr.modelData.sizeH; color: c.soft; font.family: c.mono; font.pixelSize: 11 }
                Btn { id: dtb; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                      height: 24; fontSize: 10; text: "trash"; danger: true; confirm: true
                      opacity: dr.hot ? 1 : 0; visible: opacity > 0
                      Behavior on opacity { NumberAnimation { duration: 110 } }
                      onClicked: care.trashFile(dr.modelData.path) }
            }
            Empty { visible: dlist.count === 0; text: cd.busy ? "comparing files…" : "no duplicates ✓" }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Btn { glyph: cd.g(0xF04BA); text: "Sort into folders"; fontSize: 11; height: 28; visible: (cd.d.total || 0) > 0
                  onClicked: { cd.busy = true; care.planAsync("sort") } }
            Btn { glyph: cd.g(0xF0A7A); text: "Old installers & archives · " + (cd.d.oldInstallers || 0) + " · " + (cd.d.oldInstallersH || "0B")
                  fontSize: 11; height: 28; visible: (cd.d.oldInstallers || 0) > 0; onClicked: { cd.busy = true; care.planAsync("old") } }
            Btn { glyph: cd.g(0xF054C); text: "Undo last sort (" + (cd.d.undoCount || 0) + ")"; fontSize: 11; height: 28; visible: (cd.d.undo || 0) > 0
                  onClicked: care.undoSort() }
            Btn { glyph: cd.g(0xF0770); text: "Open"; fontSize: 11; height: 28; onClicked: care.openPath("~/Downloads") }
        }
    }

    // ── preview mode ────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6
        visible: cd.plan.kind !== ""
        spacing: 8
        Text {
            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.DemiBold
            text: cd.plan.kind === "sort" ? "Preview: move " + cd.plan.count + " files (" + cd.plan.sizeH + ") into ~/Downloads/<Type>/"
                                          : "Preview: move " + cd.plan.count + " old installers & archives (" + cd.plan.sizeH + ") to the trash"
        }
        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: c.muted; font.family: c.sans; font.pixelSize: 11
               text: cd.plan.kind === "sort" ? "nothing is overwritten — name clashes get a (1) suffix. you can undo it afterwards."
                                             : "untouched for 30+ days. they go to the trash, not deleted — restore them from there if needed." }
        ListView {
            id: plist
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; spacing: 1
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
            ScrollBar.vertical: ThinBar {}
            model: cd.plan.items || []
            delegate: Item {
                id: pr
                required property var modelData
                width: plist.width - (plist.ScrollBar.vertical.visible ? 12 : 0); height: 26
                Text { anchors { left: parent.left; leftMargin: 6; right: pto.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                       text: pr.modelData.name; color: c.soft; elide: Text.ElideMiddle; font.family: c.sans; font.pixelSize: 12 }
                Text { id: pto; anchors { right: psz.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                       text: cd.plan.kind === "sort" ? "→ " + pr.modelData.to + "/" : pr.modelData.age + " d old"
                       color: c.cyan; font.family: c.mono; font.pixelSize: 11 }
                Text { id: psz; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                       width: 56; horizontalAlignment: Text.AlignRight; text: pr.modelData.sizeH; color: c.muted; font.family: c.mono; font.pixelSize: 11 }
            }
        }
        Row {
            spacing: 8
            Btn { glyph: cd.plan.kind === "sort" ? cd.g(0xF012C) : cd.g(0xF0A7A); fontSize: 12
                  text: cd.plan.kind === "sort" ? "Move " + cd.plan.count + " files" : "Trash " + cd.plan.count + " files"
                  active: cd.plan.kind === "sort"; danger: cd.plan.kind === "old"; confirm: cd.plan.kind === "old"
                  onClicked: { cd.busy = true; care.applyPlan() } }
            Btn { text: "Cancel"; fontSize: 12; onClicked: care.cancelPlan() }
        }
    }
}
