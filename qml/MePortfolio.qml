// ME → Portfolio: portfolio documents (locker, tag "portfolio") + project cards from proj (featured ★ / hidden).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

ColumnLayout {
    id: pv
    property bool active: false
    property var meta: ({})
    property bool showHidden: false
    property var rows: []
    signal edit(var row)
    function g(cp) { return String.fromCodePoint(cp) }
    spacing: 14

    ListModel { id: pdocs }
    ListModel { id: plm }
    function reloadDocs() {
        const arr = meta.locked ? [] : (meta.pfDocs || [])
        if (pd_hh.hovered) MS.patch(pdocs, arr, "id"); else MS.sync(pdocs, arr, "id")
    }
    function apply() {
        const q = filt.text.trim().toLowerCase()
        let arr = rows.filter(r => !q || r.name.toLowerCase().indexOf(q) >= 0 || r.desc.toLowerCase().indexOf(q) >= 0 || r.chips.indexOf(q) >= 0)
        if (pg_hh.hovered && !q) { MS.patch(plm, arr, "path"); return }        // pointer on the grid: dim hidden cards, never reflow
        if (!showHidden) arr = arr.filter(r => !r.hidden)
        MS.sync(plm, arr, "path")
    }
    onMetaChanged: if (active) reloadDocs()
    onShowHiddenChanged: apply()
    onActiveChanged: if (active) { reloadDocs(); docs.portfolioAsync() }
    Component.onCompleted: if (active) { reloadDocs(); docs.portfolioAsync() }
    Connections {
        target: docs
        function onPortfolioReady() { pv.rows = JSON.parse(docs.portfolio()); pv.apply() }
    }
    Connections {
        target: proj
        enabled: pv.active
        function onChanged() { docs.portfolioAsync() }
    }

    // ── portfolio documents ──
    Panel {
        Layout.fillWidth: true; Layout.preferredHeight: 166
        label: "PORTFOLIO DOCUMENTS"; glyph: pv.g(0xF0219)
        count: pdocs.count
        action: meta.locked ? "" : pv.g(0xF0415); actionTip: "add a portfolio document (PDF / DOCX) — stored encrypted"
        onActionClicked: docs.pickAdd(false, "portfolio", "work")
        ListView {
            id: plv
            anchors.fill: parent
            orientation: ListView.Horizontal
            spacing: 10; clip: true
            model: pdocs
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.horizontal: ScrollBar { height: 6; policy: plv.contentWidth > plv.width ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            HoverHandler { id: pd_hh }
            delegate: MeDocCard {
                required property var model
                width: 330; height: plv.height - 4
                compact: true
                d: ({id: model.id, title: model.title, category: model.category, catLabel: model.catLabel, filename: model.filename, mime: model.mime,
                     kind: model.kind, ext: model.ext, size: model.size, added: model.added, expiry: model.expiry, expiryLabel: model.expiryLabel,
                     days: model.days, expState: model.expState, notes: model.notes, tags: model.tags, remind: model.remind, thumb: model.thumb})
                onEdit: pv.edit(d)
            }
            Empty {
                visible: pdocs.count === 0
                text: meta.locked ? "unlock Documents to see your portfolio files"
                    : "no portfolio document yet  ·  press  +  to add your portfolio PDF / DOCX"
            }
        }
    }

    // ── projects ──
    Panel {
        Layout.fillWidth: true; Layout.fillHeight: true
        label: "PROJECTS"; glyph: pv.g(0xF0645)
        count: plm.count
        action: pv.g(0xF0450); actionTip: "re-read projects (git info, README descriptions)"
        onActionClicked: { proj.refresh(); win.say("refreshing projects…") }
        Item {
            id: tools
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 4; rightMargin: 4; topMargin: 2 }
            height: 34
            TextField {
                id: filt
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: Math.min(320, parent.width - hidRow.width - 30); height: 34
                leftPadding: 34; rightPadding: 12
                color: c.ice; font.family: c.sans; font.pixelSize: 13
                placeholderText: "filter projects…"; placeholderTextColor: c.faint
                selectionColor: c.cyan; selectedTextColor: "#03141a"
                background: Rectangle { radius: 10; color: c.base; border.width: 1
                                        border.color: filt.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line }
                Text { anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                       text: pv.g(0xF0349); color: filt.activeFocus ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 14 }
                onTextChanged: pv.apply()
                Keys.onEscapePressed: (e) => { if (text !== "") { text = ""; e.accepted = true } else e.accepted = false }
                Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && text !== "") e.accepted = true }
            }
            Row {
                id: hidRow
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 8
                Text { anchors.verticalCenter: parent.verticalCenter; text: pv.g(0xF04CE) + " featured first"; color: c.faint; font.family: c.mono; font.pixelSize: 11 }
                Item { width: 10; height: 1 }
                CareSwitch { anchors.verticalCenter: parent.verticalCenter; on: pv.showHidden; onToggled: (w) => pv.showHidden = w }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "show hidden (" + pv.rows.filter(r => r.hidden).length + ")"
                       color: pv.showHidden ? c.soft : c.muted; font.family: c.sans; font.pixelSize: 12 }
            }
        }
        GridView {
            id: pgrid
            anchors { left: parent.left; right: parent.right; top: tools.bottom; bottom: parent.bottom; topMargin: 12 }
            readonly property int cols: Math.max(1, Math.floor(width / 320))
            cellWidth: Math.floor((width - 4) / cols); cellHeight: 168
            clip: true
            model: plm
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
            reuseItems: false
            ScrollBar.vertical: ThinBar {}
            HoverHandler { id: pg_hh }
            delegate: Item {
                id: pcell
                required property var model
                width: pgrid.cellWidth; height: pgrid.cellHeight
                Rectangle {
                    id: pc
                    readonly property bool hot: pc_hh.hovered
                    anchors { fill: parent; margins: 6 }
                    radius: 12
                    opacity: pcell.model.hidden ? 0.45 : 1
                    color: hot ? c.raised : Qt.rgba(1, 1, 1, 0.02)
                    border.width: 1
                    border.color: pcell.model.featured ? Qt.rgba(1, 0.71, 0.28, hot ? 0.55 : 0.35) : hot ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35) : c.line
                    Behavior on color { ColorAnimation { duration: 75 } }
                    Behavior on border.color { ColorAnimation { duration: 75 } }
                    Behavior on opacity { NumberAnimation { duration: 90 } }
                    HoverHandler { id: pc_hh }
                    MouseArea { anchors.fill: parent; onDoubleClicked: proj.openCode(pcell.model.path) }

                    Text {
                        id: pname
                        anchors { left: parent.left; right: star.left; top: parent.top; leftMargin: 14; rightMargin: 6; topMargin: 12 }
                        text: pcell.model.name; elide: Text.ElideRight
                        color: c.ice; font.family: c.sans; font.pixelSize: 15; font.weight: Font.DemiBold
                    }
                    MeIBtn {
                        id: star
                        anchors { right: parent.right; top: parent.top; rightMargin: 8; topMargin: 7 }
                        glyph: pcell.model.featured ? 0xF04CE : 0xF04D2; lit: pcell.model.featured; litColor: c.amber
                        tip: pcell.model.featured ? "unfeature" : "feature this project (shown first)"
                        onClicked: docs.toggleFeatured(pcell.model.path)
                    }
                    Text {
                        id: pdesc
                        anchors { left: parent.left; right: parent.right; top: pname.bottom; leftMargin: 14; rightMargin: 14; topMargin: 6 }
                        height: 40
                        text: pcell.model.desc || (pcell.model.msg ? "last commit: " + pcell.model.msg : "no description — add one to README.md")
                        wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                        color: pcell.model.desc ? c.soft : c.faint; font.family: c.sans; font.pixelSize: 12; lineHeight: 1.15
                    }
                    Row {
                        id: chipRow
                        anchors { left: parent.left; top: pdesc.bottom; leftMargin: 14; topMargin: 8 }
                        spacing: 5
                        Repeater {
                            model: pcell.model.chips ? pcell.model.chips.split(", ") : []
                            Chip { required property var modelData; text: modelData; height: 18
                                   tint: modelData.indexOf("wp") === 0 || modelData === "wordpress" || modelData === "php" ? "#7aa7ff" : c.cyan }
                        }
                    }
                    Text {
                        anchors { left: parent.left; right: pacts.left; bottom: parent.bottom; leftMargin: 14; rightMargin: 8; bottomMargin: 13 }
                        text: (pcell.model.github !== "" ? pcell.g(0xF02A4) + " " + pcell.model.github : pcell.model.remote !== "" ? pcell.model.remote.replace("https://", "") : "local only")
                              + (pcell.model.rel ? "  ·  " + pcell.model.rel : "")
                        elide: Text.ElideRight; color: c.faint; font.family: c.mono; font.pixelSize: 10
                    }
                    Row {
                        id: pacts
                        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 8; bottomMargin: 6 }
                        spacing: 2
                        opacity: pc.hot ? 1 : 0.5
                        Behavior on opacity { NumberAnimation { duration: 80 } }
                        MeIBtn { glyph: 0xF02A4; visible: pcell.model.remote !== ""; tip: "open " + pcell.model.remote; onClicked: docs.openUrl(pcell.model.remote) }
                        MeIBtn { glyph: 0xF0770; tip: "open folder"; onClicked: proj.folder(pcell.model.path) }
                        MeIBtn { glyph: pcell.model.hidden ? 0xF0208 : 0xF0209; tip: pcell.model.hidden ? "show in portfolio" : "hide from portfolio"
                                 onClicked: docs.toggleHidden(pcell.model.path) }
                    }
                }
                function g(cp) { return String.fromCodePoint(cp) }
            }
        }
        Empty {
            visible: plm.count === 0
            text: pv.rows.length === 0 ? "reading your git projects…" : filt.text !== "" ? "no project matches" : "every project is hidden  ·  turn on  show hidden"
        }
    }
}
