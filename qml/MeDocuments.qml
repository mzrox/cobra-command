// ME → Documents: category rail · search · card grid · add (picker or drag & drop).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Item {
    id: dv
    property bool active: false
    property var meta: ({})
    property string cat: "all"
    property bool trash: false
    signal edit(var row)
    function g(cp) { return String.fromCodePoint(cp) }

    ListModel { id: lm }
    function reload() {
        if (!meta.loaded) { lm.clear(); return }
        let rows = JSON.parse(docs.list(filt.text, cat === "all" || cat === "expiring" ? "" : cat))
        if (cat === "expiring") rows = rows.filter(r => r.expState === "soon" || r.expState === "expired").sort((a, b) => a.days - b.days)
        if (grid_hh.hovered && filt.text.trim() === "") MS.patch(lm, rows, "id"); else MS.sync(lm, rows, "id")
    }
    onMetaChanged: if (active) reload()
    onActiveChanged: if (active) reload()
    Component.onCompleted: if (active) reload()
    onCatChanged: reload()

    DropArea {
        id: drop
        anchors.fill: parent
        onDropped: (d) => {
            if (!d.hasUrls) return
            docs.addPaths(JSON.stringify(d.urls.map(u => u.toString())), dv.trash, "", dv.cat === "all" || dv.cat === "expiring" ? "" : dv.cat)
            d.accept(Qt.CopyAction)
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 14

        // ── categories ──
        Panel {
            Layout.preferredWidth: 220; Layout.fillHeight: true
            label: "LOCKER"; glyph: dv.g(0xF099D)
            Column {
                anchors.fill: parent
                spacing: 3
                Repeater {
                    model: [{key: "all", label: "All documents", glyph: 0xF0219}].concat(dv.meta.categories || [])
                           .concat([{key: "expiring", label: "Expiring", glyph: 0xF00F0}])
                    Rectangle {
                        id: crow
                        required property var modelData
                        readonly property bool cur: dv.cat === modelData.key
                        readonly property int n: modelData.key === "all" ? (dv.meta.total || 0) : modelData.key === "expiring" ? (dv.meta.expiring || 0)
                                                 : ((dv.meta.cats || {})[modelData.key] || 0)
                        width: parent.width; height: 34; radius: 9
                        color: cur ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.13) : crow_hh.hovered ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
                        Behavior on color { ColorAnimation { duration: 70 } }
                        Text { id: cg; anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                               text: dv.g(crow.modelData.glyph); color: crow.cur ? c.cyan : crow.modelData.key === "expiring" && crow.n > 0 ? c.amber : c.muted
                               font.family: c.mono; font.pixelSize: 15 }
                        Text { anchors { left: cg.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                               text: crow.modelData.label; color: crow.cur ? c.ice : crow_hh.hovered ? c.soft : c.soft
                               font.family: c.sans; font.pixelSize: 13; font.weight: crow.cur ? Font.DemiBold : Font.Normal }
                        Text { anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                               text: crow.n; visible: crow.n > 0
                               color: crow.modelData.key === "expiring" ? c.amber : crow.cur ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 11 }
                        HoverHandler { id: crow_hh }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: dv.cat = crow.modelData.key }
                    }
                }
            }
            Text {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                wrapMode: Text.WordWrap; lineHeight: 1.35
                text: "Files are encrypted on disk. Open makes a temporary decrypted copy in RAM (tmpfs) that is deleted after 10 minutes."
                color: c.faint; font.family: c.sans; font.pixelSize: 11
            }
        }

        // ── grid ──
        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true
            Item {
                id: tools
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 4; rightMargin: 4; topMargin: 2 }
                height: 36
                TextField {
                    id: filt
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    width: Math.min(340, parent.width - addBtn.width - trashRow.width - 40)
                    height: 34
                    leftPadding: 34; rightPadding: 12
                    color: c.ice; font.family: c.sans; font.pixelSize: 13
                    placeholderText: "search title, tags, notes…"; placeholderTextColor: c.faint
                    selectionColor: c.cyan; selectedTextColor: "#03141a"
                    background: Rectangle { radius: 10; color: c.base; border.width: 1
                                            border.color: filt.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                                            Behavior on border.color { ColorAnimation { duration: 140 } } }
                    Text { anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                           text: dv.g(0xF0349); color: filt.activeFocus ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 14 }
                    onTextChanged: dv.reload()
                    Keys.onEscapePressed: (e) => { if (text !== "") { text = ""; e.accepted = true } else e.accepted = false }
                    Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && text !== "") e.accepted = true }
                }
                Row {
                    id: trashRow
                    anchors { right: addBtn.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    CareSwitch { anchors.verticalCenter: parent.verticalCenter; on: dv.trash; onToggled: (w) => dv.trash = w }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: "move originals to trash"; color: dv.trash ? c.soft : c.muted
                           font.family: c.sans; font.pixelSize: 12 }
                }
                Rectangle {                                       // filled accent: the main action
                    id: addBtn
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    height: 34; width: at.implicitWidth + 34; radius: 17
                    color: ama.pressed ? c.accentPress : ama_hh.hovered ? c.accentHover : c.cyan
                    scale: ama.pressed ? 0.96 : 1
                    Behavior on color { ColorAnimation { duration: 70 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                    Text { id: at; anchors.centerIn: parent; text: dv.g(0xF0415) + "  Add documents"; color: "#03141a"
                           font.family: c.sans; font.pixelSize: 13; font.weight: Font.DemiBold }
                    HoverHandler { id: ama_hh }
                    MouseArea { id: ama; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: docs.pickAdd(dv.trash, "", dv.cat === "all" || dv.cat === "expiring" ? "" : dv.cat) }
                    ToolTip.visible: ama_hh.hovered; ToolTip.delay: 500; ToolTip.text: "pick files — or drop them anywhere on this tab"
                }
            }

            GridView {
                id: grid
                anchors { left: parent.left; right: parent.right; top: tools.bottom; bottom: parent.bottom; topMargin: 12 }
                readonly property int cols: Math.max(1, Math.floor(width / 236))
                cellWidth: Math.floor((width - 4) / cols); cellHeight: 270
                clip: true
                model: lm
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                reuseItems: false
                cacheBuffer: 540
                ScrollBar.vertical: ThinBar {}
                HoverHandler { id: grid_hh }
                delegate: Item {
                    id: cell
                    required property var model
                    required property int index
                    width: grid.cellWidth; height: grid.cellHeight
                    MeDocCard {
                        anchors { fill: parent; margins: 6 }
                        d: ({id: cell.model.id, title: cell.model.title, category: cell.model.category, catLabel: cell.model.catLabel,
                             filename: cell.model.filename, mime: cell.model.mime, kind: cell.model.kind, ext: cell.model.ext, size: cell.model.size,
                             added: cell.model.added, expiry: cell.model.expiry, expiryLabel: cell.model.expiryLabel, days: cell.model.days,
                             expState: cell.model.expState, notes: cell.model.notes, tags: cell.model.tags, remind: cell.model.remind, thumb: cell.model.thumb})
                        onEdit: dv.edit(d)
                    }
                }
            }
            Empty {
                visible: lm.count === 0
                text: !dv.meta.loaded ? (dv.meta.error || "opening the locker…")
                    : filt.text !== "" ? "nothing matches “" + filt.text + "”"
                    : dv.cat === "expiring" ? "nothing expires within 90 days"
                    : dv.cat !== "all" ? "no documents in this category yet"
                    : "your locker is empty\n\ndrop passport scans, ID cards, degrees, contracts… here\nor press  + Add documents"
            }
        }
    }

    Rectangle {                                              // drop target highlight
        anchors.fill: parent
        visible: drop.containsDrag
        radius: 14
        color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.08)
        border.width: 2; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6)
        Text { anchors.centerIn: parent; text: dv.g(0xF099D) + "  drop to encrypt into the locker"; color: c.cyan; font.family: c.sans; font.pixelSize: 16; font.weight: Font.DemiBold }
    }
}
