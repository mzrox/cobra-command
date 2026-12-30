// Me → Portfolio: portfolio documents (locker, tag "portfolio") + git project cards (featured first, hide/show).
import QtQuick
import QtQuick.Controls.Basic as C
import "MeSync.js" as MS

Item {
    id: pv
    property bool active: false
    property var meta: ({})
    property bool showHidden: false
    property var rows: []
    property bool loaded: false
    signal edit(var row)

    ListModel { id: pdocs }
    ListModel { id: plm }
    function reloadDocs() {
        const arr = meta.locked ? [] : (meta.pfDocs || [])
        if (pdh.hovered) MS.patch(pdocs, arr, "id"); else MS.sync(pdocs, arr, "id")
    }
    function apply() {
        const q = filt.text.trim().toLowerCase()
        let arr = rows.filter(r => !q || r.name.toLowerCase().indexOf(q) >= 0 || r.desc.toLowerCase().indexOf(q) >= 0 || r.chips.indexOf(q) >= 0)
        if (pgh.hovered && !q) { MS.patch(plm, arr, "path"); return }       // pointer on the grid: hidden cards dim, never reflow
        if (!showHidden) arr = arr.filter(r => !r.hidden)
        MS.sync(plm, arr, "path")
    }
    readonly property int hiddenCount: rows.filter(r => r.hidden).length
    onMetaChanged: if (active) reloadDocs()
    onShowHiddenChanged: apply()
    onActiveChanged: if (active) { reloadDocs(); docs.portfolioAsync() }
    Connections { target: docs; function onPortfolioReady() { pv.rows = JSON.parse(docs.portfolio()); pv.loaded = true; pv.apply() } }
    Connections { target: proj; enabled: pv.active; function onChanged() { docs.portfolioAsync() } }

    // ── portfolio documents ──
    UiSection {
        id: dsec
        width: parent.width; title: "Portfolio documents"; count: pdocs.count ? String(pdocs.count) : ""
        UiButton { text: "Add"; icon: "plus"; size: "sm"; enabled: !pv.meta.locked && !!pv.meta.loaded; onClicked: docs.pickAdd(false, "portfolio", "work") }
    }
    ListView {
        id: plv
        anchors { left: parent.left; right: parent.right; top: dsec.bottom; topMargin: 8 }
        height: 64
        orientation: ListView.Horizontal; spacing: 8; clip: true
        model: pdocs
        boundsBehavior: Flickable.StopAtBounds
        HoverHandler { id: pdh }
        delegate: Rectangle {
            id: dc
            required property var model
            required property int index
            readonly property bool hot: dch.hovered
            width: 320; height: 60; radius: t.r3
            color: hot ? Qt.alpha(t.ink, .055) : Qt.alpha(t.ink, .028)
            Behavior on color { ColorAnimation { duration: t.fast } }
            HoverHandler { id: dch }
            MouseArea { anchors.fill: parent; onDoubleClicked: docs.open(dc.model.id) }
            Rectangle { id: di; width: 36; height: 36; radius: t.r2; color: Qt.alpha(t.ink, .04); anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                        UiIcon { anchors.centerIn: parent; name: dc.model.kind === "pdf" ? "file-text" : "file-type"; size: 17; color: t.ink3 } }
            Column {
                anchors { left: di.right; leftMargin: 12; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 2
                Text { width: parent.width; text: dc.model.title; elide: Text.ElideRight; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium }
                Text { width: parent.width; text: dc.model.ext + "  ·  " + dc.model.size + "  ·  " + dc.model.added; elide: Text.ElideRight
                       color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; opacity: dc.hot ? 0 : 1 }
            }
            Row {
                anchors { right: parent.right; rightMargin: 6; bottom: parent.bottom; bottomMargin: 4 }
                spacing: 0; opacity: dc.hot ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: t.fast } }
                UiIconButton { icon: "external-link"; box: 26; iconSize: 14; tip: "Open"; onClicked: docs.open(dc.model.id) }
                UiIconButton { icon: "copy"; box: 26; iconSize: 14; tip: "Copy file"; onClicked: docs.copyFile(dc.model.id) }
                UiIconButton { icon: "download"; box: 26; iconSize: 14; tip: "Save a copy as…"; onClicked: docs.saveAs(dc.model.id) }
                UiIconButton { icon: "pencil"; box: 26; iconSize: 14; tip: "Edit details"; onClicked: pv.edit(JSON.parse(JSON.stringify(pdocs.get(dc.index)))) }
                MeConfirmButton { box: 26; iconSize: 14; tip: "Remove from the locker"; onConfirmed: docs.delete(dc.model.id) }
            }
        }
        Row {
            visible: pdocs.count === 0
            anchors.verticalCenter: parent.verticalCenter; spacing: 10
            UiIcon { name: pv.meta.locked ? "lock" : "file-up"; size: 16; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
            Text { text: pv.meta.locked ? "Unlock Documents to see your portfolio files." : "No portfolio document yet — add your portfolio PDF or DOCX; it's stored encrypted."
                   color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    // ── projects ──
    UiSection {
        id: psec
        anchors { top: plv.bottom; topMargin: 22 }
        width: parent.width; title: "Projects"; count: plm.count ? String(plm.count) : ""
        UiIconButton { icon: "refresh-cw"; tip: "Re-read projects (git info, README descriptions)"; onClicked: { proj.refresh(); win.say("Refreshing projects…") } }
    }
    Item {
        id: tools
        anchors { left: parent.left; right: parent.right; top: psec.bottom; topMargin: 8 }
        height: 36
        UiInput {
            id: filt
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            width: Math.min(300, parent.width - hid.width - 24)
            icon: "search"; placeholder: "Filter projects…"
            input.onTextChanged: pv.apply()
            Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && filt.text !== "") e.accepted = true }
            Keys.onEscapePressed: (e) => { if (filt.text !== "") filt.text = ""; else e.accepted = false }
        }
        Row {
            id: hid
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 14
            Row { spacing: 6; anchors.verticalCenter: parent.verticalCenter
                  UiIcon { name: "star"; size: 13; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                  Text { text: "Featured first"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter } }
            Rectangle { width: 1; height: 20; color: t.line; anchors.verticalCenter: parent.verticalCenter }
            Row { spacing: 8; anchors.verticalCenter: parent.verticalCenter
                  UiToggle { on: pv.showHidden; onToggled: pv.showHidden = !pv.showHidden; anchors.verticalCenter: parent.verticalCenter }
                  Text { text: "Show hidden" + (pv.hiddenCount ? " (" + pv.hiddenCount + ")" : ""); color: pv.showHidden ? t.ink2 : t.ink3
                         font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter } }
        }
    }
    GridView {
        id: pgrid
        anchors { left: parent.left; right: parent.right; top: tools.bottom; bottom: parent.bottom; topMargin: 12; leftMargin: -5; rightMargin: -5 }
        readonly property int cols: Math.max(1, Math.floor(width / 300))
        cellWidth: Math.floor(width / cols); cellHeight: 156
        clip: true; model: plm
        boundsBehavior: Flickable.StopAtBounds; flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        reuseItems: false
        C.ScrollBar.vertical: UiScrollBar {}
        HoverHandler { id: pgh }
        delegate: Item {
            id: pcell
            required property var model
            width: pgrid.cellWidth; height: pgrid.cellHeight
            Rectangle {
                id: pc
                readonly property bool hot: pch.hovered
                anchors { fill: parent; margins: 5 }
                radius: t.r3
                opacity: pcell.model.hidden ? 0.45 : 1
                color: pcell.model.featured ? Qt.alpha(t.accent, pc.hot ? .09 : .055) : pc.hot ? Qt.alpha(t.ink, .055) : Qt.alpha(t.ink, .028)
                Behavior on color { ColorAnimation { duration: t.fast } }
                Behavior on opacity { NumberAnimation { duration: t.fast } }
                HoverHandler { id: pch }
                MouseArea { anchors.fill: parent; onDoubleClicked: proj.openCode(pcell.model.path) }
                UiBrackets { visible: !!pcell.model.featured; inset: 4; len: 7; tone: Qt.alpha(t.accent, .55) }

                Text {
                    id: pname
                    anchors { left: parent.left; right: star.left; top: parent.top; leftMargin: 14; rightMargin: 6; topMargin: 13 }
                    text: pcell.model.name; elide: Text.ElideRight; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.DemiBold
                }
                UiIconButton {
                    id: star
                    anchors { right: parent.right; top: parent.top; rightMargin: 8; topMargin: 7 }
                    icon: "star"; box: 28; iconSize: 15; active: !!pcell.model.featured
                    tip: pcell.model.featured ? "Unfeature" : "Feature this project (shown first)"
                    onClicked: docs.toggleFeatured(pcell.model.path)
                }
                Text {
                    id: pdesc
                    anchors { left: parent.left; right: parent.right; top: pname.bottom; leftMargin: 14; rightMargin: 14; topMargin: 6 }
                    height: 38
                    text: pcell.model.desc || (pcell.model.msg ? "Last commit: " + pcell.model.msg : "No description — add one to README.md")
                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; lineHeight: 1.15
                    color: pcell.model.desc ? t.ink2 : t.ink3; font.pixelSize: t.fsSmall
                }
                Row {
                    anchors { left: parent.left; top: pdesc.bottom; leftMargin: 14; topMargin: 8 }
                    spacing: 5
                    Repeater { model: pcell.model.chips ? pcell.model.chips.split(", ") : []
                               UiBadge { required property var modelData; text: modelData } }
                }
                Text {
                    anchors { left: parent.left; right: pacts.left; bottom: parent.bottom; leftMargin: 14; rightMargin: 8; bottomMargin: 13 }
                    text: (pcell.model.github !== "" ? pcell.model.github : pcell.model.remote !== "" ? pcell.model.remote.replace("https://", "") : "local only")
                          + (pcell.model.rel ? "  ·  " + pcell.model.rel : "")
                    elide: Text.ElideRight; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                }
                Row {
                    id: pacts
                    anchors { right: parent.right; bottom: parent.bottom; rightMargin: 8; bottomMargin: 6 }
                    spacing: 0
                    opacity: pc.hot ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: t.fast } }
                    UiIconButton { icon: "github"; visible: pcell.model.remote !== ""; box: 28; iconSize: 15; tip: "Open " + pcell.model.remote.replace("https://", ""); onClicked: docs.openUrl(pcell.model.remote) }
                    UiIconButton { icon: "folder-open"; box: 28; iconSize: 15; tip: "Open folder"; onClicked: proj.folder(pcell.model.path) }
                    UiIconButton { icon: pcell.model.hidden ? "eye" : "eye-off"; box: 28; iconSize: 15
                                   tip: pcell.model.hidden ? "Show in portfolio" : "Hide from portfolio"; onClicked: docs.toggleHidden(pcell.model.path) }
                }
            }
        }
    }
    UiEmpty {
        visible: plm.count === 0
        anchors { horizontalCenter: parent.horizontalCenter; top: tools.bottom; topMargin: 56 }
        icon: !pv.loaded ? "loader-circle" : filt.text !== "" ? "search-x" : "folder-git-2"
        text: !pv.loaded ? "Reading your git projects…" : pv.rows.length === 0 ? "No git projects found" : filt.text !== "" ? "No project matches" : "Every project is hidden"
        hint: pv.loaded && pv.rows.length > 0 && filt.text === "" ? "Turn on Show hidden to bring them back." : ""
    }
}
