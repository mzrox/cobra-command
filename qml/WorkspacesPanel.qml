// WORKSPACES panel on the WORK tab (workspaces.py, context `wsp`): open a set of apps / folders / URLs / terminals / VS Code
// plus a saved window layout in one click · save the current layout · quick arrangements · suggested per git project.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Panel {
    id: pnl
    property bool active: false          // true while the WORK tab is on screen: only poll/animate then
    property string mode: "list"         // list | edit
    property bool saving: false          // "save layout" name row
    property string busy: ""
    property string editId: ""
    property int editLayout: 0
    property int addKind: 0
    property var sugg: []
    property string _raw: ""
    property string _rawS: ""
    readonly property var kinds: ["code", "term", "url", "folder", "app"]
    readonly property var kindHint: ({code: "~/path/to/project", term: "~/path (terminal opens here)", url: "https://… or localhost:4321",
                                      folder: "~/folder", app: "desktop id (org.kde.dolphin) or command"})
    readonly property var kindGlyph: ({code: 0xF0A1E, term: 0xF018D, url: 0xF059F, folder: 0xF024B, app: 0xF003B, cmd: 0xF018D})
    label: "WORKSPACES"; glyph: String.fromCodePoint(0xF0570)
    count: mode === "list" ? wsModel.count : -1
    action: mode === "list" ? "+" : ""
    actionTip: "new workspace"
    onActionClicked: edit("")

    function g(cp) { return String.fromCodePoint(cp) }
    function reload() {
        const j = wsp.list()
        if (j !== _raw) { _raw = j; MS.sync(wsModel, JSON.parse(j).map(w => ({wid: w.id, name: w.name, sub: w.sub, nLayout: w.nLayout})), "wid") }
        const s = wsp.suggestions()
        if (s !== _rawS) { _rawS = s; sugg = JSON.parse(s) }
    }
    function edit(id) {
        editId = id
        itemModel.clear()
        const w = id ? JSON.parse(wsp.get(id)) : {}
        nameF.text = w.name || ""
        for (const it of (w.items || [])) itemModel.append({t: it.t, v: it.v})
        editLayout = (w.layout || []).length
        addF.text = ""
        mode = "edit"
        nameF.forceActiveFocus()
    }
    function collect() {
        const items = []
        for (let i = 0; i < itemModel.count; i++) items.push({t: itemModel.get(i).t, v: itemModel.get(i).v})
        if (addF.text.trim() !== "") items.push({t: kinds[addKind], v: addF.text.trim()})
        return {id: editId, name: nameF.text.trim(), items: items}
    }
    function saveEdit() {
        const id = wsp.saveWorkspace(JSON.stringify(collect()))
        if (id) { editId = id; mode = "list"; reload() }
    }
    onActiveChanged: if (active) { reload(); wsp.refreshSuggestions() }
    Component.onCompleted: reload()
    Connections { target: wsp
                  function onChanged() { if (pnl.active) pnl.reload() }
                  function onStatus(t) { pnl.busy = t } }

    ListModel { id: wsModel }
    ListModel { id: itemModel }

    // ═════ list ═════
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 4
        spacing: 8
        visible: pnl.mode === "list"

        Flickable {
            id: fl
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; contentHeight: lc.height
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ThinBar {}
            Column {
                id: lc
                width: fl.width - 6
                spacing: 2
                Repeater {
                    model: wsModel
                    Rectangle {
                        id: wr
                        required property string wid
                        required property string name
                        required property string sub
                        required property int nLayout
                        width: lc.width; height: 44; radius: 9
                        readonly property bool hot: wrMa_hh.hovered || opB.hovered || edB.hovered || dlB.hovered || dlB.armed
                        color: wrMa.pressed ? Qt.rgba(1, 1, 1, 0.08) : hot ? c.raised : "transparent"
                        scale: wrMa.pressed ? 0.98 : 1
                        Behavior on color { ColorAnimation { duration: 70 } }
                        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                        HoverHandler { id: wrMa_hh }
                        MouseArea { id: wrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { wsp.open(wr.wid); win.hideWin() } }
                        Text { id: wg; anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                               text: pnl.g(wr.nLayout > 0 ? 0xF0570 : 0xF0C2E); color: wr.hot ? c.cyan : c.muted; font.family: c.mono; font.pixelSize: 15
                               Behavior on color { ColorAnimation { duration: 70 } } }
                        Column {
                            anchors { left: wg.right; leftMargin: 10; right: btns.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            spacing: 2
                            Text { width: parent.width; text: wr.name; elide: Text.ElideRight; color: c.ice; font.family: c.sans; font.pixelSize: 12; font.weight: Font.Medium }
                            Text { width: parent.width; text: wr.sub; elide: Text.ElideRight; color: c.faint; font.family: c.mono; font.pixelSize: 10 }
                        }
                        Row {
                            id: btns
                            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            spacing: 4
                            opacity: wr.hot ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { NumberAnimation { duration: 120 } }
                            Btn { id: opB; text: "open"; fontSize: 11; implicitHeight: 26; active: true; onClicked: { wsp.open(wr.wid); win.hideWin() } }
                            Btn { id: edB; glyph: pnl.g(0xF03EB); fontSize: 10; implicitHeight: 26; implicitWidth: 26; onClicked: pnl.edit(wr.wid) }
                            Btn { id: dlB; glyph: "✕"; fontSize: 9; implicitHeight: 26; implicitWidth: armed ? 52 : 26; danger: true; confirm: true
                                  onClicked: wsp.remove(wr.wid) }
                        }
                    }
                }
                Text { visible: wsModel.count === 0; width: lc.width; topPadding: 6; bottomPadding: 6; horizontalAlignment: Text.AlignHCenter
                       text: "no workspaces yet — “+” to build one,\npick a project below, or save the current layout"
                       color: c.faint; font.family: c.mono; font.pixelSize: 11; lineHeight: 1.4 }
                Text { visible: pnl.sugg.length > 0; topPadding: 8; bottomPadding: 2; leftPadding: 4
                       text: "SUGGESTED"; color: c.faint; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 2 }
                Repeater {
                    model: pnl.sugg.slice(0, wsModel.count > 3 ? 2 : 4)
                    Rectangle {
                        id: sr
                        required property var modelData
                        width: lc.width; height: 38; radius: 9
                        color: srMa_hh.hovered || adB.hovered ? c.raised : "transparent"
                        Behavior on color { ColorAnimation { duration: 70 } }
                        HoverHandler { id: srMa_hh }
                        MouseArea { id: srMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                        ToolTip.visible: srMa_hh.hovered; ToolTip.delay: 600; ToolTip.text: sr.modelData.short
                        Text { id: sg; anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                               text: pnl.g(0xF02A2); color: c.faint; font.family: c.mono; font.pixelSize: 14 }
                        Column {
                            anchors { left: sg.right; leftMargin: 10; right: adB.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            spacing: 1
                            Text { width: parent.width; text: sr.modelData.name; elide: Text.ElideRight; color: c.soft; font.family: c.sans; font.pixelSize: 12 }
                            Text { width: parent.width; text: sr.modelData.sub; elide: Text.ElideRight; color: c.faint; font.family: c.mono; font.pixelSize: 10 }
                        }
                        Btn { id: adB; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                              text: "create"; glyph: "+"; fontSize: 11; implicitHeight: 26; onClicked: wsp.addSuggestion(sr.modelData.path) }
                    }
                }
            }
        }

        Text { visible: pnl.busy !== ""; Layout.fillWidth: true; text: pnl.busy; elide: Text.ElideRight
               color: c.cyan; font.family: c.mono; font.pixelSize: 10 }

        RowLayout {                                              // save layout · quick arrangements
            Layout.fillWidth: true
            spacing: 6
            visible: !pnl.saving
            Btn { text: "save layout"; glyph: pnl.g(0xF0193); fontSize: 11; implicitHeight: 28
                  onClicked: { pnl.saving = true; saveF.text = ""; saveF.forceActiveFocus() } }
            Item { Layout.fillWidth: true }
            Btn { glyph: pnl.g(0xF0BCC); fontSize: 12; implicitHeight: 28; implicitWidth: 34
                  ToolTip.visible: hovered; ToolTip.delay: 400; ToolTip.text: "left / right halves — the two most recent windows"
                  onClicked: { wsp.preset("halves"); win.hideWin() } }
            Btn { glyph: pnl.g(0xF0293); fontSize: 12; implicitHeight: 28; implicitWidth: 34
                  ToolTip.visible: hovered; ToolTip.delay: 400; ToolTip.text: "focus centre — the most recent window"
                  onClicked: { wsp.preset("centre"); win.hideWin() } }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            visible: pnl.saving
            Field { id: saveF; Layout.fillWidth: true; placeholderText: "layout name (windows on this desktop)"
                    Keys.onReturnPressed: saveRow.go(); Keys.onEnterPressed: saveRow.go(); Keys.onEscapePressed: pnl.saving = false
                    Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true } }
            Btn { id: saveRow; glyph: "✓"; implicitWidth: 30; implicitHeight: 30; active: true
                  function go() { wsp.saveLayout(saveF.text, false); pnl.saving = false }
                  onClicked: go() }
            Btn { glyph: "✕"; implicitWidth: 30; implicitHeight: 30; onClicked: pnl.saving = false }
        }
    }

    // ═════ editor ═════
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 4
        spacing: 7
        visible: pnl.mode === "edit"

        Field { id: nameF; Layout.fillWidth: true; placeholderText: "workspace name"; font.pixelSize: 13
                Keys.onReturnPressed: pnl.saveEdit(); Keys.onEnterPressed: pnl.saveEdit(); Keys.onEscapePressed: pnl.mode = "list"
                Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true } }

        ListView {
            id: il
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; spacing: 3
            boundsBehavior: Flickable.StopAtBounds
            model: itemModel
            ScrollBar.vertical: ThinBar {}
            delegate: RowLayout {
                id: ir
                required property int index
                required property string t
                required property string v
                width: il.width - 6
                spacing: 5
                KindChip { kind: ir.t; onClicked: itemModel.setProperty(ir.index, "t", pnl.kinds[(pnl.kinds.indexOf(ir.t) + 1) % pnl.kinds.length]) }
                Field { Layout.fillWidth: true; implicitHeight: 28; text: ir.v; font.pixelSize: 11
                        onTextEdited: itemModel.setProperty(ir.index, "v", text) }
                Btn { glyph: "✕"; fontSize: 9; implicitHeight: 24; implicitWidth: 24; danger: true; onClicked: itemModel.remove(ir.index) }
            }
            Text { anchors.centerIn: parent; visible: itemModel.count === 0; text: "add apps, folders, URLs, terminals, VS Code…"
                   color: c.faint; font.family: c.mono; font.pixelSize: 11 }
        }

        RowLayout {                                              // add an item
            Layout.fillWidth: true
            spacing: 5
            KindChip { kind: pnl.kinds[pnl.addKind]; onClicked: pnl.addKind = (pnl.addKind + 1) % pnl.kinds.length }
            Field { id: addF; Layout.fillWidth: true; implicitHeight: 28; font.pixelSize: 11; placeholderText: pnl.kindHint[pnl.kinds[pnl.addKind]]
                    Keys.onReturnPressed: addB.go(); Keys.onEnterPressed: addB.go() }
            Btn { id: addB; glyph: "+"; implicitWidth: 28; implicitHeight: 28; active: addF.text.trim() !== ""
                  function go() { if (addF.text.trim() === "") return; itemModel.append({t: pnl.kinds[pnl.addKind], v: addF.text.trim()}); addF.text = "" }
                  onClicked: go() }
        }

        RowLayout {                                              // layout + save
            Layout.fillWidth: true
            spacing: 6
            Text { Layout.fillWidth: true; elide: Text.ElideRight
                   text: pnl.editLayout > 0 ? pnl.g(0xF0570) + " " + pnl.editLayout + " windows saved" : "no window layout"
                   color: pnl.editLayout > 0 ? c.soft : c.faint; font.family: c.mono; font.pixelSize: 10 }
            Btn { text: pnl.editLayout > 0 ? "re-capture" : "capture"; fontSize: 11; implicitHeight: 26
                  ToolTip.visible: hovered; ToolTip.delay: 400; ToolTip.text: "store the windows on this desktop as this workspace's layout"
                  onClicked: {
                      const id = wsp.saveWorkspace(JSON.stringify(pnl.collect()))
                      if (!id) return
                      pnl.editId = id; addF.text = ""
                      wsp.saveLayout(nameF.text.trim(), false)
                      pnl.mode = "list"
                  } }
            Btn { visible: pnl.editLayout > 0; glyph: "✕"; fontSize: 9; implicitHeight: 26; implicitWidth: armed ? 52 : 26; danger: true; confirm: true
                  ToolTip.visible: hovered && !armed; ToolTip.delay: 400; ToolTip.text: "forget the layout"
                  onClicked: { wsp.clearLayout(pnl.editId); pnl.editLayout = 0 } }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Item { Layout.fillWidth: true }
            Btn { text: "cancel"; fontSize: 11; implicitHeight: 28; onClicked: pnl.mode = "list" }
            Btn { text: "save"; glyph: "✓"; fontSize: 11; implicitHeight: 28; active: nameF.text.trim() !== ""; onClicked: pnl.saveEdit() }
        }
    }

    component KindChip: Rectangle {
        id: kc
        property string kind: "app"
        signal clicked()
        implicitWidth: 66; implicitHeight: 26; radius: 13
        color: kcMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.26) : kcMa_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.16) : Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.08)
        scale: kcMa.pressed ? 0.95 : 1
        Behavior on color { ColorAnimation { duration: 70 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Row {
            anchors.centerIn: parent; spacing: 5
            Text { text: String.fromCodePoint(pnl.kindGlyph[kc.kind] || 0xF003B); color: c.cyan; font.family: c.mono; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
            Text { text: kc.kind; color: c.cyan; font.family: c.mono; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
        }
        HoverHandler { id: kcMa_hh }
        MouseArea { id: kcMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: kc.clicked() }
        ToolTip.visible: kcMa_hh.hovered; ToolTip.delay: 600; ToolTip.text: "click to change the type"
    }
    component Field: TextField {
        id: tf
        implicitHeight: 30
        leftPadding: 9; rightPadding: 9
        color: c.ice; font.family: c.sans; font.pixelSize: 12
        placeholderTextColor: c.faint
        selectionColor: c.cyan; selectedTextColor: "#03141a"
        background: Rectangle { radius: 8; color: c.base; border.width: 1
                                border.color: tf.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                                Behavior on border.color { ColorAnimation { duration: 140 } } }
    }
}
