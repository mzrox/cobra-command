// Screenshot gallery: lazy thumbnail grid (newest first) · hover actions · drag out · large preview (←/→, Esc).
// The list arrives from shots.listed (QFileSystemWatcher in Python) — nothing polls.
import QtQuick
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Item {
    id: gal
    property bool active: false
    property string lastJson: ""
    property var tools: ({ocr: false, ocrHint: "", annotate: ""})
    readonly property int count: shotModel.count
    property string previewPath: ""
    readonly property bool previewOpen: previewPath !== ""
    ListModel { id: shotModel }

    function url(p) { return "file://" + p.split("/").map(encodeURIComponent).join("/") }
    function load(json) {
        if (json === lastJson) return
        lastJson = json
        MS.sync(shotModel, JSON.parse(json), "path")
        if (previewOpen && indexOf(previewPath) < 0) previewPath = ""
    }
    function indexOf(p) { for (let i = 0; i < shotModel.count; i++) if (shotModel.get(i).path === p) return i; return -1 }
    function openPreview(p) { previewPath = p; pv.forceActiveFocus() }
    function closePreview() { previewPath = ""; q.forceActiveFocus() }
    function step(d) {
        const i = indexOf(previewPath)
        if (i < 0 || !shotModel.count) return
        previewPath = shotModel.get((i + d + shotModel.count) % shotModel.count).path
    }
    function act(op, p) {
        if (op === "copy") shots.copyImage(p)
        else if (op === "ocr") shots.copyText(p)
        else if (op === "annotate") { shots.annotate(p); win.say("opening in " + (tools.annotate || "the image viewer") + "…") }
        else if (op === "ai") { win.go("ai"); shots.toAi(p); win.say("attached to the AI chat") }
        else if (op === "folder") shots.reveal(p)
        else if (op === "open") shots.openFile(p)
        else if (op === "trash") shots.trash(p)
    }
    function take() { win.hideWin(); shots.take() }

    Component.onCompleted: { tools = JSON.parse(shots.tools()); load(shots.list()) }
    Timer { running: shots.devStart() === "preview" && shotModel.count > 0; interval: 300; onTriggered: gal.openPreview(shotModel.get(1).path) }
    onActiveChanged: if (active) { load(shots.list()); shots.scanAsync() }   // rescan once: refreshes the "ago" labels
    Connections {
        target: shots
        function onListed(json) { if (gal.active || gal.lastJson === "") gal.load(json) }
        function onChanged() { gal.tools = JSON.parse(shots.tools()) }
    }

    GridView {
        id: gv
        anchors { fill: parent; leftMargin: -5; rightMargin: -5 }      // cards have 5 px margins: their edges line up with the panel body
        clip: true
        readonly property int cols: Math.max(2, Math.floor(width / 220))
        cellWidth: Math.floor((width - 12) / cols)                       // 12 px kept free for the scrollbar
        cellHeight: Math.round(cellWidth * 0.62) + 40
        cacheBuffer: 200
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        model: shotModel
        ScrollBar.vertical: ThinBar {}
        add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } }
        delegate: Item {
            id: cell
            required property string path
            required property string name
            required property string ago
            required property int index
            width: gv.cellWidth; height: gv.cellHeight
            readonly property bool hot: hh.hovered || ma.pressed
            Drag.active: ma.drag.active
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction
            Drag.mimeData: ({"text/uri-list": gal.url(cell.path) + "\r\n", "text/plain": cell.path})
            Drag.imageSource: gal.url(cell.path)
            Drag.imageSourceSize: Qt.size(180, 112)
            Item { id: dragProxy }

            Rectangle {
                id: card
                anchors.fill: parent; anchors.margins: 5
                radius: 12
                color: cell.hot ? c.raised : Qt.rgba(1, 1, 1, 0.02)
                border.width: 1
                border.color: cell.hot ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : c.line
                scale: ma.pressed ? 0.97 : 1
                Behavior on color { ColorAnimation { duration: 70 } }
                Behavior on border.color { ColorAnimation { duration: 70 } }
                Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                HoverHandler { id: hh }

                Rectangle {
                    id: thumbBox
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 5 }
                    height: parent.height - 38
                    radius: 8; color: c.base; clip: true
                    Image {
                        id: thumb
                        anchors.fill: parent
                        source: gal.url(cell.path)
                        asynchronous: true; cache: true
                        sourceSize.width: 320
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 160 } }
                    }
                    Text { anchors.centerIn: parent; visible: thumb.status !== Image.Ready
                           text: thumb.status === Image.Error ? "can't read" : "…"; color: c.faint; font.family: c.mono; font.pixelSize: 11 }
                }
                Text {
                    anchors { left: parent.left; leftMargin: 10; right: agoT.left; rightMargin: 8; bottom: parent.bottom; bottomMargin: 10 }
                    text: cell.name; elide: Text.ElideMiddle; textFormat: Text.PlainText
                    color: cell.hot ? c.ice : c.soft; font.family: c.sans; font.pixelSize: 12
                    Behavior on color { ColorAnimation { duration: 70 } }
                }
                Text { id: agoT; anchors { right: parent.right; rightMargin: 10; bottom: parent.bottom; bottomMargin: 10 }
                       text: cell.ago; color: c.faint; font.family: c.mono; font.pixelSize: 10 }

                MouseArea {
                    id: ma
                    anchors.fill: parent
                    cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    drag.target: dragProxy
                    drag.threshold: 8
                    onClicked: gal.openPreview(cell.path)
                    onDoubleClicked: shots.openFile(cell.path)
                }

                Row {                                          // hover actions (above the MouseArea)
                    anchors { horizontalCenter: thumbBox.horizontalCenter; bottom: thumbBox.bottom; bottomMargin: 8 }
                    spacing: 5
                    opacity: hh.hovered ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    ShotIconBtn { dark: true; size: 26; cp: 0xF018F; tip: "Copy image"; onClicked: gal.act("copy", cell.path) }
                    ShotIconBtn { dark: true; size: 26; cp: 0xF113A; tip: gal.tools.ocr ? "Copy text (OCR)" : "Copy text — needs: " + gal.tools.ocrHint; onClicked: gal.act("ocr", cell.path) }
                    ShotIconBtn { dark: true; size: 26; cp: 0xF03EB; tip: "Annotate" + (gal.tools.annotate ? " (" + gal.tools.annotate + ")" : ""); onClicked: gal.act("annotate", cell.path) }
                    ShotIconBtn { dark: true; size: 26; cp: 0xF06A9; tip: "Ask AI about this"; onClicked: gal.act("ai", cell.path) }
                    ShotIconBtn { dark: true; size: 26; cp: 0xF0770; tip: "Show in folder"; onClicked: gal.act("folder", cell.path) }
                    ShotIconBtn { dark: true; size: 26; cp: 0xF01B4; tip: "Move to trash"; danger: true; confirm: true; onClicked: gal.act("trash", cell.path) }
                }
            }
        }
        Empty { visible: gv.count === 0
                text: "no screenshots yet\nfolders: " + JSON.parse(shots.folders()).map(d => d.replace(/^\/home\/[^/]+/, "~")).join("  ·  ") + "\ntake one with the button above" }
    }

    // ── large preview ──────────────────────────────────────────────────
    Rectangle {
        id: pv
        anchors.fill: parent
        visible: opacity > 0
        opacity: gal.previewOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
        radius: 10
        color: c.base
        focus: gal.previewOpen
        Keys.onShortcutOverride: (e) => { e.accepted = gal.previewOpen && (e.key === Qt.Key_Escape || e.key === Qt.Key_Left || e.key === Qt.Key_Right) }
        Keys.onEscapePressed: gal.closePreview()
        Keys.onLeftPressed: gal.step(-1)
        Keys.onRightPressed: gal.step(1)
        readonly property int idx: gal.previewOpen ? gal.indexOf(gal.previewPath) : -1
        MouseArea { anchors.fill: parent; onClicked: gal.closePreview(); onWheel: (w) => gal.step(w.angleDelta.y > 0 ? -1 : 1) }

        Item {
            id: stage
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: pbar.top; margins: 14; leftMargin: 56; rightMargin: 56 }
            Image {                                            // the cached thumbnail while the big one decodes
                anchors.fill: parent
                source: gal.previewOpen ? gal.url(gal.previewPath) : ""
                asynchronous: true; cache: true; sourceSize.width: 320
                fillMode: Image.PreserveAspectFit
                visible: big.status !== Image.Ready
            }
            Image {
                id: big
                anchors.fill: parent
                source: gal.previewOpen ? gal.url(gal.previewPath) : ""
                asynchronous: true; cache: false
                sourceSize: Qt.size(Math.max(1, stage.width), Math.max(1, stage.height))
                fillMode: Image.PreserveAspectFit
                smooth: true; mipmap: true
            }
            MouseArea { x: (parent.width - big.paintedWidth) / 2; y: (parent.height - big.paintedHeight) / 2
                        width: big.paintedWidth; height: big.paintedHeight; onDoubleClicked: shots.openFile(gal.previewPath) }
        }
        ShotIconBtn { anchors { left: parent.left; leftMargin: 14; verticalCenter: stage.verticalCenter } size: 34; dark: true; cp: 0xF0141; tip: "Previous (←)"; onClicked: gal.step(-1) }
        ShotIconBtn { anchors { right: parent.right; rightMargin: 14; verticalCenter: stage.verticalCenter } size: 34; dark: true; cp: 0xF0142; tip: "Next (→)"; onClicked: gal.step(1) }
        ShotIconBtn { anchors { right: parent.right; rightMargin: 14; top: parent.top; topMargin: 14 } size: 30; dark: true; cp: 0xF0156; tip: "Close (Esc)"; onClicked: gal.closePreview() }

        Item {
            id: pbar
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 14 }
            height: 34
            Text {
                anchors { left: parent.left; leftMargin: 4; right: pacts.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
                text: pv.idx >= 0 ? (pv.idx + 1) + " / " + shotModel.count + "    " + shotModel.get(pv.idx).name + "   ·   " + shotModel.get(pv.idx).ago : ""
                textFormat: Text.PlainText; elide: Text.ElideMiddle
                color: c.soft; font.family: c.mono; font.pixelSize: 12
            }
            Row {
                id: pacts
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 6
                Btn { glyph: String.fromCodePoint(0xF018F); text: "Copy"; fontSize: 11; onClicked: gal.act("copy", gal.previewPath) }
                Btn { glyph: String.fromCodePoint(0xF113A); text: "Text"; fontSize: 11; onClicked: gal.act("ocr", gal.previewPath) }
                Btn { glyph: String.fromCodePoint(0xF03EB); text: "Annotate"; fontSize: 11; onClicked: gal.act("annotate", gal.previewPath) }
                Btn { glyph: String.fromCodePoint(0xF06A9); text: "Ask AI"; fontSize: 11; onClicked: gal.act("ai", gal.previewPath) }
                Btn { glyph: String.fromCodePoint(0xF0770); text: "Folder"; fontSize: 11; onClicked: gal.act("folder", gal.previewPath) }
                Btn { glyph: String.fromCodePoint(0xF01B4); text: "Trash"; fontSize: 11; danger: true; confirm: true
                      onClicked: { const p = gal.previewPath; gal.step(1); if (gal.previewPath === p) gal.previewPath = ""; gal.act("trash", p) } }
            }
        }
    }
}
