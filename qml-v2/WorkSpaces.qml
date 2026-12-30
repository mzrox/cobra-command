// Work › Workspaces (workspaces.py, `wsp`): open a set of apps / folders / URLs / terminals / VS Code plus a saved
// window layout in one go · save the current layout · quick arrangements · suggestions from git projects · editor.
import QtQuick
import QtQuick.Controls.Basic as C
import "WorkSync.js" as WS

Item {
    id: wv
    property bool active: false
    property bool editing: false
    property bool saving: false
    property string busy: ""
    property string selId: ""
    property var sugg: []
    property string _raw: ""
    property string _rawS: ""
    // editor state
    property string editId: ""
    property int editLayout: 0
    property int addKind: 0
    property int menuFor: -2                                 // item index whose kind menu is open (-1 = add row)

    readonly property var kinds: ["code", "term", "url", "folder", "app"]
    readonly property var kindLabel: ({code: "VS Code", term: "Terminal", url: "URL", folder: "Folder", app: "App", cmd: "Command"})
    readonly property var kindIcon: ({code: "code-xml", term: "terminal", url: "globe", folder: "folder", app: "app-window", cmd: "terminal"})
    readonly property var kindHint: ({code: "~/path/to/project", term: "~/path — a terminal opens here", url: "https://… or localhost:4321",
                                      folder: "~/folder", app: "Desktop id (org.kde.dolphin) or a command"})

    function reload() {
        const j = wsp.list()
        if (j !== _raw) {
            _raw = j
            WS.sync(wsModel, JSON.parse(j).map(w => ({wid: w.id, name: w.name, sub: w.sub, nLayout: w.nLayout,
                                                       kinds: (w.items || []).map(i => i.t).slice(0, 6).join(",")})), "wid")
            if (wsModel.count && indexOf(selId) < 0) selId = wsModel.get(0).wid
        }
        const s = wsp.suggestions()
        if (s !== _rawS) { _rawS = s; sugg = JSON.parse(s) }
    }
    function indexOf(id) { for (let i = 0; i < wsModel.count; i++) if (wsModel.get(i).wid === id) return i; return -1 }
    function move(d) {
        if (!wsModel.count) return
        const i = indexOf(selId)
        selId = wsModel.get(Math.max(0, Math.min(wsModel.count - 1, i < 0 ? 0 : i + d))).wid
    }
    function openWs(id) { wsp.open(id); win.hideWin() }
    function startSave() { saving = true; saveF.text = ""; saveF.focusInput() }
    function doSave() { wsp.saveLayout(saveF.text, false); saving = false }
    function edit(id) {
        editId = id
        itemModel.clear()
        const w = id ? JSON.parse(wsp.get(id)) : {}
        nameF.text = w.name || ""
        for (const it of (w.items || [])) itemModel.append({k: it.t, v: it.v})
        editLayout = (w.layout || []).length
        addF.text = ""; addKind = 0
        saving = false
        editing = true
        nameF.focusInput()
    }
    function collect() {
        const items = []
        for (let i = 0; i < itemModel.count; i++) items.push({t: itemModel.get(i).k, v: itemModel.get(i).v})
        if (addF.text.trim() !== "") items.push({t: kinds[addKind], v: addF.text.trim()})
        return {id: editId, name: nameF.text.trim(), items: items}
    }
    function saveEdit() {
        const id = wsp.saveWorkspace(JSON.stringify(collect()))
        if (id) { editId = id; selId = id; editing = false; reload() }
    }
    function addItem() {
        if (addF.text.trim() === "") return
        itemModel.append({k: kinds[addKind], v: addF.text.trim()}); addF.text = ""; addF.focusInput()
    }

    onActiveChanged: if (active) { reload(); wsp.refreshSuggestions() } else kindMenu.close()
    Component.onCompleted: reload()
    Connections {
        target: wsp
        function onChanged() { if (wv.active) wv.reload() }
        function onStatus(s) { wv.busy = s }
    }

    ListModel { id: wsModel }
    ListModel { id: itemModel }

    // ═════ list ═════
    Flickable {
        id: fl
        anchors.fill: parent
        visible: !wv.editing
        contentHeight: lc.height + 32
        clip: true; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}

        Column {
            id: lc
            x: 36; width: fl.width - 72
            spacing: 10

            // save-layout bar
            Rectangle {
                visible: wv.saving
                width: parent.width; height: 56; radius: t.r3
                color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
                Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }
                Keys.onEscapePressed: wv.saving = false
                UiIcon { id: si; name: "save"; size: 16; color: t.ink3; anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter } }
                UiInput { id: saveF; h: 34; anchors { left: si.right; leftMargin: 12; right: sbtn.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                          placeholder: "Name this layout — the windows on this desktop are saved"; onAccepted: wv.doSave() }
                Row {
                    id: sbtn; spacing: 6
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    UiButton { text: "Cancel"; variant: "ghost"; onClicked: wv.saving = false }
                    UiButton { text: "Save layout"; variant: "primary"; onClicked: wv.doSave() }
                }
            }

            // restoring status (live)
            Row {
                visible: wv.busy !== ""
                spacing: 8; leftPadding: 4
                WorkGlowDot { pulse: wv.active; anchors.verticalCenter: parent.verticalCenter }
                Text { text: wv.busy; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            }

            ListView {
                id: lv
                width: parent.width
                height: contentHeight
                interactive: false
                spacing: 2
                model: wsModel
                Keys.onUpPressed: wv.move(-1)
                Keys.onDownPressed: wv.move(1)
                Keys.onReturnPressed: if (wv.selId) wv.openWs(wv.selId)
                Keys.onEnterPressed: if (wv.selId) wv.openWs(wv.selId)
                delegate: Rectangle {
                    id: wr
                    required property string wid
                    required property string name
                    required property string sub
                    required property int nLayout
                    required property string kinds
                    readonly property bool sel: wv.selId === wid
                    readonly property bool hot: wh.hovered
                    width: lv.width; height: 60; radius: t.r2
                    color: sel ? Qt.alpha(t.accent, ma.pressed ? .20 : .13) : ma.pressed ? Qt.alpha(t.ink, .08) : hot ? Qt.alpha(t.ink, .045) : "transparent"
                    Behavior on color { ColorAnimation { duration: t.fast } }
                    HoverHandler { id: wh }
                    MouseArea { id: ma; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: { wv.selId = wr.wid; lv.forceActiveFocus() }
                                onDoubleClicked: wv.openWs(wr.wid) }
                    Rectangle { visible: wr.sel; width: 10; height: 10; radius: 5; color: Qt.alpha(t.accent, .25); anchors { left: parent.left; verticalCenter: parent.verticalCenter } }
                    Rectangle { visible: wr.sel; width: 4; height: 4; radius: 2; color: t.accent; anchors { left: parent.left; leftMargin: 3; verticalCenter: parent.verticalCenter } }
                    Rectangle {
                        id: tile
                        width: 36; height: 36; radius: t.r2; color: Qt.alpha(t.ink, .05)
                        anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                        UiIcon { anchors.centerIn: parent; name: wr.nLayout > 0 ? "layout-grid" : "app-window"; size: 17; color: wr.sel ? t.accent : t.ink2 }
                    }
                    Column {
                        anchors { left: tile.right; leftMargin: 12; right: trail.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        spacing: 3
                        Text { width: parent.width; text: wr.name; elide: Text.ElideRight; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium }
                        Text { width: parent.width; text: wr.sub; elide: Text.ElideRight; color: t.ink3; font.pixelSize: t.fsSmall }
                    }
                    Item {
                        id: trail
                        width: 196; height: parent.height
                        anchors { right: parent.right; rightMargin: 12 }
                        // item kinds (resting) ↔ actions (hover/selected), opacity only
                        Row {
                            anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                            spacing: 8
                            opacity: wr.hot || wr.sel ? 0 : 1
                            Behavior on opacity { NumberAnimation { duration: t.fast } }
                            Repeater {
                                model: wr.kinds ? wr.kinds.split(",") : []
                                UiIcon { required property string modelData; name: wv.kindIcon[modelData] || "app-window"; size: 14; color: t.ink3 }
                            }
                            Text { visible: wr.nLayout > 0; text: wr.nLayout + " win"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                        }
                        Row {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 4
                            opacity: wr.hot || wr.sel ? 1 : 0; enabled: wr.hot || wr.sel
                            Behavior on opacity { NumberAnimation { duration: t.fast } }
                            UiIconButton { icon: "pencil"; tip: "Edit"; box: 28; iconSize: 15; anchors.verticalCenter: parent.verticalCenter; onClicked: wv.edit(wr.wid) }
                            WorkConfirmIcon { box: 28; iconSize: 15; label: "Delete workspace"; anchors.verticalCenter: parent.verticalCenter; onConfirmed: wsp.remove(wr.wid) }
                            UiButton { text: "Open"; icon: "play"; size: "sm"; variant: "primary"; onClicked: wv.openWs(wr.wid) }
                        }
                    }
                }
            }

            UiEmpty {
                visible: wsModel.count === 0
                anchors.horizontalCenter: parent.horizontalCenter; topPadding: 24; bottomPadding: 12
                icon: "layout-grid"; text: "No workspaces yet"
                hint: "A workspace opens apps, folders, URLs, terminals and VS Code — and puts the windows back where they were — in one go. Build one, save the current layout, or start from a project below."
                actionText: "New workspace"
                onAction: wv.edit("")
            }

            // suggestions
            Item { width: 1; height: 8; visible: wv.sugg.length > 0 }
            UiSection { visible: wv.sugg.length > 0; width: parent.width; title: "Suggested"; subtitle: "from your git projects" }
            Repeater {
                model: wv.sugg.slice(0, wsModel.count > 3 ? 3 : 5)
                UiRow {
                    id: sgr
                    required property var modelData
                    width: lc.width; icon: "folder-git-2"; title: modelData.name; subtitle: modelData.sub; alwaysShowActions: true
                    UiButton { text: "Create"; icon: "plus"; size: "sm"; onClicked: wsp.addSuggestion(sgr.modelData.path) }
                }
            }

            // quick arrangements
            Item { width: 1; height: 8 }
            UiSection { width: parent.width; title: "Arrange windows"; subtitle: "the most recent windows on this desktop" }
            Row {
                spacing: 8
                UiButton { text: "Side by side"; icon: "columns-2"; onClicked: { wsp.preset("halves"); win.hideWin() }
                           HoverHandler { id: h1 } UiTooltip { target: parent; shown: h1.hovered; text: "Left / right halves — the two most recent windows" } }
                UiButton { text: "Focus centre"; icon: "focus"; onClicked: { wsp.preset("centre"); win.hideWin() }
                           HoverHandler { id: h2 } UiTooltip { target: parent; shown: h2.hovered; text: "Centre the most recent window" } }
            }
        }
    }

    // ═════ editor ═════
    Flickable {
        id: ed
        anchors.fill: parent
        visible: wv.editing
        contentHeight: ec.height + 32
        clip: true; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}
        Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && !kindMenu.opened) e.accepted = true }
        Keys.onEscapePressed: wv.editing = false

        Column {
            id: ec
            x: 36; width: Math.min(ed.width - 72, 760)
            spacing: 14

            Row {
                spacing: 8
                UiIconButton { icon: "chevron-left"; tip: "Back (Esc)"; onClicked: wv.editing = false; anchors.verticalCenter: parent.verticalCenter }
                Text { text: wv.editId ? "Edit workspace" : "New workspace"; color: t.ink; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold
                       anchors.verticalCenter: parent.verticalCenter }
            }
            UiInput { id: nameF; width: parent.width; h: 40; placeholder: "Workspace name"; onAccepted: wv.saveEdit() }

            UiSection { width: parent.width; title: "Opens"; count: itemModel.count ? String(itemModel.count) : "" }
            Column {
                width: parent.width; spacing: 6
                Repeater {
                    model: itemModel
                    Item {
                        id: ir
                        required property int index
                        required property string k
                        required property string v
                        width: ec.width; height: 34
                        WorkKindButton { id: kb; kind: ir.k; label: wv.kindLabel[ir.k] || ir.k; icon: wv.kindIcon[ir.k] || "app-window"
                                         anchors.verticalCenter: parent.verticalCenter
                                         onClicked: { wv.menuFor = ir.index; kindMenu.openAt(kb) } }
                        UiInput { anchors { left: kb.right; leftMargin: 6; right: parent.right; rightMargin: addB.width + 6; verticalCenter: parent.verticalCenter }
                                  h: 34; clearable: false; text: ir.v; onTextChanged: if (text !== ir.v) itemModel.setProperty(ir.index, "v", text) }
                        UiIconButton { id: rm; icon: "x"; tip: "Remove"; anchors { right: parent.right; rightMargin: addB.width - width; verticalCenter: parent.verticalCenter }
                                       onClicked: itemModel.remove(ir.index) }
                    }
                }
                Text { visible: itemModel.count === 0; text: "Add the apps, folders, URLs, terminals and projects this workspace should open."
                       color: t.ink3; font.pixelSize: t.fsSmall; leftPadding: 2; bottomPadding: 4 }
                Item {
                    width: ec.width; height: 34
                    WorkKindButton { id: akb; kind: wv.kinds[wv.addKind]; label: wv.kindLabel[wv.kinds[wv.addKind]]; icon: wv.kindIcon[wv.kinds[wv.addKind]]
                                     anchors.verticalCenter: parent.verticalCenter
                                     onClicked: { wv.menuFor = -1; kindMenu.openAt(akb) } }
                    UiInput { id: addF; anchors { left: akb.right; leftMargin: 6; right: addB.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                              h: 34; placeholder: wv.kindHint[wv.kinds[wv.addKind]]; onAccepted: wv.addItem() }
                    UiButton { id: addB; anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: "Add"; icon: "plus"
                               enabled: addF.text.trim() !== ""; onClicked: wv.addItem() }
                }
            }

            Item { width: 1; height: 4 }
            Rectangle {
                width: parent.width; height: 56; radius: t.r3
                color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
                UiIcon { id: li; name: "layout-grid"; size: 16; color: wv.editLayout > 0 ? t.ink2 : t.ink3
                         anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter } }
                Column {
                    anchors { left: li.right; leftMargin: 12; right: lb.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 2
                    Text { text: wv.editLayout > 0 ? "Window layout · " + wv.editLayout + " windows" : "No window layout"; color: t.ink; font.pixelSize: t.fsBody
                           font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
                    Text { text: "Capture stores where the windows on this desktop are, and restores them on open"; color: t.ink3; font.pixelSize: t.fsSmall
                           width: parent.width; elide: Text.ElideRight }
                }
                Row {
                    id: lb; spacing: 4
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    WorkConfirmIcon { visible: wv.editLayout > 0; box: 30; label: "Forget the layout"; anchors.verticalCenter: parent.verticalCenter
                                      onConfirmed: { wsp.clearLayout(wv.editId); wv.editLayout = 0 } }
                    UiButton { text: wv.editLayout > 0 ? "Re-capture" : "Capture"; size: "sm"; icon: "scan"
                               onClicked: {
                                   const id = wsp.saveWorkspace(JSON.stringify(wv.collect()))
                                   if (!id) return
                                   wv.editId = id; addF.text = ""
                                   wsp.saveLayout(nameF.text.trim(), false)
                                   wv.editing = false
                               } }
                }
            }

            Item { width: 1; height: 4 }
            Row {
                anchors.right: parent.right; spacing: 8
                UiButton { text: "Cancel"; variant: "ghost"; onClicked: wv.editing = false }
                UiButton { text: "Save workspace"; icon: "check"; variant: "primary"; enabled: nameF.text.trim() !== ""; onClicked: wv.saveEdit() }
            }
        }
    }

    UiMenu {
        id: kindMenu
        width: 190
        items: wv.kinds.map(k => ({text: wv.kindLabel[k], icon: wv.kindIcon[k], action: k}))
        onTriggered: (k) => {
            if (wv.menuFor === -1) wv.addKind = wv.kinds.indexOf(k)
            else if (wv.menuFor >= 0 && wv.menuFor < itemModel.count) itemModel.setProperty(wv.menuFor, "k", k)
            wv.menuFor = -2
        }
    }
}
