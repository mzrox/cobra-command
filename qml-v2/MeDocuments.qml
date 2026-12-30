// Me → Documents: search · category filter chips · "expiring soon" instrument strip · grid/list of locker documents.
// Add via the header button (file picker) or drag & drop anywhere on this view.
import QtQuick
import QtQuick.Controls.Basic as C
import "MeSync.js" as MS

Item {
    id: dv
    property bool active: false
    property var meta: ({})
    property string cat: "all"
    property string mode: "grid"                          // grid | list
    property var expRows: []
    property string _exp: ""
    signal edit(var row)
    readonly property string addCat: cat === "all" || cat === "expiring" ? "" : cat
    readonly property var view: mode === "grid" ? grid : list
    function catIcon(k) {
        return ({all: "files", identity: "id-card", education: "graduation-cap", work: "briefcase", finance: "landmark",
                 health: "heart-pulse", travel: "plane", other: "archive", expiring: "hourglass"})[k] || "file"
    }
    function pickAdd() { docs.pickAdd(true, "", addCat) }     // moves files in: originals removed once encrypted
    function focusSearch() { filt.focusInput() }

    ListModel { id: lm }
    function reload() {
        if (!meta.loaded) { lm.clear(); expRows = []; _exp = ""; return }
        const all = docs.list("", "")
        if (all !== _exp) {
            _exp = all
            expRows = JSON.parse(all).filter(r => r.expState === "soon" || r.expState === "expired").sort((a, b) => a.days - b.days)
        }
        const c = cat === "all" || cat === "expiring" ? "" : cat          // not addCat: inside onCatChanged that binding may be stale
        let rows = JSON.parse(docs.list(filt.text, c))
        if (cat === "expiring") rows = rows.filter(r => r.expState === "soon" || r.expState === "expired").sort((a, b) => a.days - b.days)
        if ((gh.hovered || lh.hovered) && filt.text.trim() === "") MS.patch(lm, rows, "id"); else MS.sync(lm, rows, "id")
    }
    function row(i) { const m = lm.get(i); return m ? JSON.parse(JSON.stringify(m)) : null }
    onMetaChanged: if (active || !meta.loaded) reload()          // locked: clear rows (and their thumbnails) even while hidden
    onActiveChanged: if (active) reload()
    onCatChanged: reload()

    DropArea {
        id: drop
        anchors.fill: parent
        onDropped: (d) => {
            if (!d.hasUrls) return
            docs.addPaths(JSON.stringify(d.urls.map(u => u.toString())), true, "", dv.addCat)
            d.accept(Qt.CopyAction)
        }
    }

    component Chip: Rectangle {
        id: ch
        property string key
        property string label
        property int count: 0
        property bool warn: false
        readonly property bool cur: dv.cat === key
        height: 30; radius: t.r2
        width: cr.implicitWidth + 22
        color: cur ? Qt.alpha(t.accent, chm.pressed ? .22 : .14) : chm.pressed ? Qt.alpha(t.ink, .10) : chh.hovered ? Qt.alpha(t.ink, .06) : Qt.alpha(t.ink, .03)
        Behavior on color { ColorAnimation { duration: t.fast } }
        Row {
            id: cr; anchors.centerIn: parent; spacing: 7
            UiIcon { name: dv.catIcon(ch.key); size: 14; color: ch.cur ? t.accent : ch.warn && ch.count > 0 ? t.warning : t.ink3; anchors.verticalCenter: parent.verticalCenter }
            Text { text: ch.label; color: ch.cur ? t.ink : chh.hovered ? t.ink : t.ink2; font.pixelSize: t.fsSmall; font.weight: ch.cur ? Font.Medium : Font.Normal
                   anchors.verticalCenter: parent.verticalCenter }
            Text { visible: ch.count > 0; text: ch.count; color: ch.cur ? t.accent : ch.warn ? t.warning : t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                   font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
        }
        HoverHandler { id: chh; cursorShape: Qt.PointingHandCursor }
        MouseArea { id: chm; anchors.fill: parent; onClicked: dv.cat = ch.key }
    }

    // ── toolbar ──
    Item {
        id: tools
        width: parent.width; height: 36
        UiInput {
            id: filt
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            width: Math.min(320, parent.width - toolRight.width - 24)
            icon: "search"; placeholder: "Search titles, tags, notes…"
            input.onTextChanged: dv.reload()
            Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && filt.text !== "") e.accepted = true }
            Keys.onEscapePressed: (e) => { if (filt.text !== "") filt.text = ""; else e.accepted = false }
            Keys.onDownPressed: { if (lm.count) { dv.view.currentIndex = Math.max(0, dv.view.currentIndex); dv.view.forceActiveFocus() } }
            onAccepted: if (lm.count) docs.open(lm.get(Math.max(0, dv.view.currentIndex)).id)
        }
        Row {
            id: toolRight
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 14
            Row {
                spacing: 2; anchors.verticalCenter: parent.verticalCenter
                UiIconButton { icon: "layout-grid"; tip: "Grid"; active: dv.mode === "grid"; onClicked: dv.mode = "grid" }
                UiIconButton { icon: "list"; tip: "List"; active: dv.mode === "list"; onClicked: dv.mode = "list" }
            }
        }
    }

    // ── category chips ──
    Flow {
        id: chips
        anchors { left: parent.left; right: parent.right; top: tools.bottom; topMargin: 14 }
        spacing: 6
        Chip { key: "all"; label: "All"; count: dv.meta.total || 0 }
        Repeater {
            model: dv.meta.categories || []
            Chip { required property var modelData; key: modelData.key; label: modelData.label; count: (dv.meta.cats || {})[modelData.key] || 0 }
        }
        Chip { key: "expiring"; label: "Expiring"; count: dv.meta.expiring || 0; warn: true }
    }

    // ── expiring soon: instrument strip ──
    Rectangle {
        id: strip
        readonly property bool shown: dv.expRows.length > 0 && dv.cat !== "expiring" && filt.text === ""
        anchors { left: parent.left; right: parent.right; top: chips.bottom; topMargin: shown ? 16 : 0 }
        height: shown ? 78 : 0; visible: shown
        radius: t.r3; color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
        UiBrackets { inset: 4; len: 8; tone: dv.expRows.some(r => r.expState === "expired") ? Qt.alpha(t.danger, .6) : Qt.alpha(t.warning, .55) }
        Column {
            id: stripHead
            anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
            width: 132; spacing: 4
            Row { spacing: 7
                  UiIcon { name: "hourglass"; size: 14; color: t.warning; anchors.verticalCenter: parent.verticalCenter }
                  Text { text: "Expiring soon"; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter } }
            Text { text: dv.expRows.length + " within 90 days"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
        }
        Rectangle { id: sdiv; anchors { left: stripHead.right; leftMargin: 8; top: parent.top; bottom: parent.bottom; margins: 16 } width: 1; color: t.line }
        Row {
            id: cells
            anchors { left: sdiv.right; leftMargin: 6; right: allBtn.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
            readonly property int n: Math.max(1, Math.min(dv.expRows.length, Math.floor(width / 190)))
            Repeater {
                model: dv.expRows.slice(0, cells.n)
                Rectangle {
                    id: ec
                    required property var modelData
                    readonly property bool bad: modelData.expState === "expired"
                    width: cells.width / cells.n; height: 54; radius: t.r2
                    color: ecm.pressed ? Qt.alpha(t.ink, .08) : ech.hovered ? Qt.alpha(t.ink, .05) : "transparent"
                    Behavior on color { ColorAnimation { duration: t.fast } }
                    Text { id: dn; x: 12; anchors.verticalCenter: parent.verticalCenter
                           text: Math.abs(ec.modelData.days); color: ec.bad ? t.danger : t.warning
                           font.family: t.mono; font.pixelSize: 24; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                    Column {
                        anchors { left: dn.right; leftMargin: 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Text { text: ec.bad ? "days ago" : "days left"; color: ec.bad ? t.danger : t.warning; font.family: t.mono; font.pixelSize: t.fsMicro }
                        Text { width: parent.width; text: ec.modelData.title; elide: Text.ElideRight; color: t.ink; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
                        Text { width: parent.width; text: (ec.bad ? "expired " : "") + ec.modelData.expiryLabel; elide: Text.ElideRight; color: t.ink3; font.pixelSize: t.fsMicro }
                    }
                    HoverHandler { id: ech; cursorShape: Qt.PointingHandCursor }
                    MouseArea { id: ecm; anchors.fill: parent; onClicked: dv.edit(ec.modelData) }
                    UiTooltip { target: ec; text: "Edit dates and reminder"; shown: ech.hovered }
                }
            }
        }
        UiButton { id: allBtn; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                   text: "View all"; icon: "arrow-right"; variant: "ghost"; size: "sm"; onClicked: dv.cat = "expiring" }
    }

    // ── grid ──
    GridView {
        id: grid
        visible: dv.mode === "grid"
        anchors { left: parent.left; right: parent.right; top: strip.bottom; bottom: parent.bottom; topMargin: 16; leftMargin: -5; rightMargin: -5 }
        readonly property int cols: Math.max(1, Math.floor(width / 214))
        cellWidth: Math.floor(width / cols); cellHeight: 262
        clip: true; model: lm
        boundsBehavior: Flickable.StopAtBounds; flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        reuseItems: false; cacheBuffer: 520
        currentIndex: -1; keyNavigationEnabled: true; highlightFollowsCurrentItem: false
        C.ScrollBar.vertical: UiScrollBar {}
        Keys.onReturnPressed: if (currentIndex >= 0) docs.open(lm.get(currentIndex).id)
        Keys.onEnterPressed: if (currentIndex >= 0) docs.open(lm.get(currentIndex).id)
        Keys.onUpPressed: (e) => { if (currentIndex < cols) filt.focusInput(); else e.accepted = false }
        HoverHandler { id: gh }
        delegate: Item {
            id: cell
            required property var model
            required property int index
            width: grid.cellWidth; height: grid.cellHeight
            MeDocCard {
                anchors { fill: parent; margins: 5 }
                selected: grid.activeFocus && grid.currentIndex === cell.index
                d: ({id: cell.model.id, title: cell.model.title, category: cell.model.category, catLabel: cell.model.catLabel,
                     filename: cell.model.filename, mime: cell.model.mime, kind: cell.model.kind, ext: cell.model.ext, size: cell.model.size,
                     added: cell.model.added, expiry: cell.model.expiry, expiryLabel: cell.model.expiryLabel, days: cell.model.days,
                     expState: cell.model.expState, notes: cell.model.notes, tags: cell.model.tags, remind: cell.model.remind, thumb: cell.model.thumb})
                onEdit: dv.edit(d)
                onPicked: { grid.currentIndex = cell.index; grid.forceActiveFocus() }
            }
        }
    }

    // ── list ──
    ListView {
        id: list
        visible: dv.mode === "list"
        anchors { left: parent.left; right: parent.right; top: strip.bottom; bottom: parent.bottom; topMargin: 12 }
        clip: true; model: lm; spacing: 1
        boundsBehavior: Flickable.StopAtBounds; flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        currentIndex: -1; keyNavigationEnabled: true; highlightFollowsCurrentItem: false
        C.ScrollBar.vertical: UiScrollBar {}
        Keys.onReturnPressed: if (currentIndex >= 0) docs.open(lm.get(currentIndex).id)
        Keys.onEnterPressed: if (currentIndex >= 0) docs.open(lm.get(currentIndex).id)
        Keys.onUpPressed: (e) => { if (currentIndex <= 0) filt.focusInput(); else e.accepted = false }
        HoverHandler { id: lh }
        delegate: Rectangle {
            id: lr
            required property var model
            required property int index
            readonly property bool sel: list.activeFocus && list.currentIndex === index
            readonly property bool hot: lrh.hovered
            width: list.width - 12; height: 52; radius: t.r2
            color: sel ? Qt.alpha(t.accent, .10) : hot ? Qt.alpha(t.ink, .045) : "transparent"
            Behavior on color { ColorAnimation { duration: t.fast } }
            HoverHandler { id: lrh }
            MouseArea { anchors.fill: parent; onClicked: { list.currentIndex = lr.index; list.forceActiveFocus() } onDoubleClicked: docs.open(lr.model.id) }
            Rectangle { visible: lr.sel; width: 4; height: 4; radius: 2; color: t.accent; anchors { left: parent.left; leftMargin: 3; verticalCenter: parent.verticalCenter } }
            Rectangle {
                id: lic; width: 32; height: 32; radius: t.r2; color: Qt.alpha(t.ink, .04)
                anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                UiIcon { anchors.centerIn: parent; size: 16; color: t.ink3
                         name: lr.model.kind === "pdf" ? "file-text" : lr.model.kind === "image" ? "image" : lr.model.kind === "doc" ? "file-type" : lr.model.kind === "sheet" ? "file-spreadsheet" : "file" }
            }
            Column {
                anchors { left: lic.right; leftMargin: 12; right: expCol.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 2
                Text { width: parent.width; text: lr.model.title; elide: Text.ElideRight; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium }
                Text { width: parent.width; elide: Text.ElideRight; color: t.ink3; font.pixelSize: t.fsSmall
                       text: lr.model.catLabel + "  ·  " + lr.model.ext + "  ·  " + lr.model.size + "  ·  added " + lr.model.added + (lr.model.tags ? "  ·  " + lr.model.tags : "") }
            }
            Item {
                id: expCol
                anchors { right: acts.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                width: 150; height: 20
                UiBadge {
                    anchors.right: parent.right
                    visible: lr.model.expiry !== ""
                    tone: lr.model.expState === "expired" ? "danger" : lr.model.expState === "soon" ? "warning" : "neutral"
                    icon: lr.model.expState === "expired" ? "circle-alert" : lr.model.expState === "soon" ? "hourglass" : "calendar-clock"
                    text: lr.model.expState === "expired" ? "Expired " + lr.model.expiryLabel : lr.model.expState === "soon" ? lr.model.days + " days left" : "Expires " + lr.model.expiryLabel
                }
            }
            Row {
                id: acts
                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                spacing: 0
                opacity: lr.hot || lr.sel ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: t.fast } }
                UiIconButton { icon: "external-link"; box: 28; iconSize: 15; tip: "Open (temporary copy, removed after 10 min)"; onClicked: docs.open(lr.model.id) }
                UiIconButton { icon: "folder-open"; box: 28; iconSize: 15; tip: "Show in folder"; onClicked: docs.reveal(lr.model.id) }
                UiIconButton { icon: "copy"; box: 28; iconSize: 15; tip: "Copy (paste it in Dolphin, a chat or an email)"; onClicked: docs.copyFile(lr.model.id) }
                UiIconButton { icon: "download"; box: 28; iconSize: 15; tip: "Save a copy as…"; onClicked: docs.saveAs(lr.model.id) }
                UiIconButton { icon: "pencil"; box: 28; iconSize: 15; tip: "Edit details"; onClicked: dv.edit(dv.row(lr.index)) }
                MeConfirmButton { tip: "Delete from the locker"; onConfirmed: docs.delete(lr.model.id) }
            }
        }
    }

    UiEmpty {
        visible: lm.count === 0
        anchors { horizontalCenter: parent.horizontalCenter; top: strip.bottom; topMargin: 72 }
        icon: !dv.meta.loaded ? (dv.meta.error ? "circle-alert" : "loader-circle") : filt.text !== "" ? "search-x" : dv.cat === "expiring" ? "calendar-check" : "folder-lock"
        text: !dv.meta.loaded ? (dv.meta.error || "Opening the locker…")
            : filt.text !== "" ? "Nothing matches “" + filt.text + "”"
            : dv.cat === "expiring" ? "Nothing expires in the next 90 days"
            : dv.cat !== "all" ? "No documents in this category yet"
            : "Your locker is empty"
        hint: !dv.meta.loaded || filt.text !== "" || dv.cat === "expiring" ? ""
            : "Drop passport scans, ID cards, degrees or contracts anywhere here. They're encrypted with AES-256 before they touch the disk."
        actionText: dv.meta.loaded && filt.text === "" && dv.cat !== "expiring" ? "Add documents" : ""
        onAction: dv.pickAdd()
    }

    // drop target
    Rectangle {
        anchors.fill: parent; anchors.margins: -6
        visible: drop.containsDrag
        radius: t.r3; color: Qt.alpha(t.accent, .07); border.width: 1; border.color: Qt.alpha(t.accent, .5)
        UiBrackets { tone: t.accent; inset: 6; len: 14 }
        Column {
            anchors.centerIn: parent; spacing: 10
            UiIcon { anchors.horizontalCenter: parent.horizontalCenter; name: "file-up"; size: 28; color: t.accent }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Drop to move into the locker"; color: t.ink; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold }
            Text { anchors.horizontalCenter: parent.horizontalCenter; color: t.ink3; font.pixelSize: t.fsSmall
                   text: (dv.addCat ? "Filed under " + dv.addCat : "Category guessed from the file name") + " · encrypted, originals removed" }
        }
    }
}
