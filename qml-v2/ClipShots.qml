// Clipboard › Screenshots: lazy thumbnail grid (newest first) · hover actions · drag out · ←/→/↑/↓ + Enter · preview overlay.
// The list arrives from shots.listed (QFileSystemWatcher in Python) — nothing polls.
import QtQuick
import QtQuick.Controls.Basic as C
import "WorkSync.js" as WS

Item {
    id: gal
    property bool active: false
    property Item overlayHost: gal
    property string lastJson: ""
    property var tools: ({ocr: false, ocrHint: "", annotate: ""})
    readonly property int count: shotModel.count
    property int sel: 0
    property string previewPath: ""
    readonly property bool previewOpen: previewPath !== ""

    function url(p) { return "file://" + p.split("/").map(encodeURIComponent).join("/") }
    function load(json) {
        if (json === lastJson) return
        lastJson = json
        WS.sync(shotModel, JSON.parse(json), "path")
        if (previewOpen && indexOf(previewPath) < 0) previewPath = ""
        if (sel >= shotModel.count) sel = Math.max(0, shotModel.count - 1)
    }
    function indexOf(p) { for (let i = 0; i < shotModel.count; i++) if (shotModel.get(i).path === p) return i; return -1 }
    function openPreview(p) { previewPath = p; pv.forceActiveFocus() }
    function closePreview() { const i = indexOf(previewPath); if (i >= 0) sel = i; previewPath = ""; gv.forceActiveFocus() }
    function step(d) {
        const i = indexOf(previewPath)
        if (i < 0 || !shotModel.count) return
        previewPath = shotModel.get((i + d + shotModel.count) % shotModel.count).path
    }
    function move(d) { if (!shotModel.count) return; sel = Math.max(0, Math.min(shotModel.count - 1, sel + d)); gv.positionViewAtIndex(sel, GridView.Contain) }
    function act(op, p) {
        if (op === "copy") shots.copyImage(p)
        else if (op === "ocr") shots.copyText(p)
        else if (op === "annotate") { shots.annotate(p); win.say("Opening in " + (tools.annotate || "the image viewer") + "…") }
        else if (op === "ai") { win.go("ai"); shots.toAi(p); win.say("Attached to the assistant") }
        else if (op === "folder") shots.reveal(p)
        else if (op === "open") shots.openFile(p)
        else if (op === "trash") shots.trash(p)
    }

    Component.onCompleted: { tools = JSON.parse(shots.tools()); load(shots.list()) }
    Timer { running: shots.devStart() === "preview" && shotModel.count > 1 && gal.active; interval: 300; onTriggered: gal.openPreview(shotModel.get(1).path) }
    onActiveChanged: { if (active) { load(shots.list()); shots.scanAsync() } else if (previewOpen) previewPath = "" }
    Connections {
        target: shots
        function onListed(json) { if (gal.active || gal.lastJson === "") gal.load(json) }
        function onChanged() { gal.tools = JSON.parse(shots.tools()) }
    }

    ListModel { id: shotModel }

    GridView {
        id: gv
        anchors { fill: parent; leftMargin: 30; rightMargin: 24 }
        clip: true
        readonly property int cols: Math.max(2, Math.floor((width - 10) / 210))
        cellWidth: Math.floor((width - 10) / cols)
        cellHeight: Math.round((cellWidth - 12) * 0.625) + 50
        cacheBuffer: 200
        boundsBehavior: Flickable.StopAtBounds
        model: shotModel
        C.ScrollBar.vertical: UiScrollBar {}
        footer: Item { width: 1; height: 24 }
        Keys.onLeftPressed: gal.move(-1)
        Keys.onRightPressed: gal.move(1)
        Keys.onUpPressed: gal.move(-gv.cols)
        Keys.onDownPressed: gal.move(gv.cols)
        Keys.onReturnPressed: if (shotModel.count) gal.openPreview(shotModel.get(gal.sel).path)
        Keys.onEnterPressed: if (shotModel.count) gal.openPreview(shotModel.get(gal.sel).path)
        Keys.onSpacePressed: if (shotModel.count) gal.openPreview(shotModel.get(gal.sel).path)

        delegate: Item {
            id: cell
            required property string path
            required property string name
            required property string ago
            required property int index
            width: gv.cellWidth; height: gv.cellHeight
            readonly property bool hot: hh.hovered
            readonly property bool picked: gal.sel === index && gv.activeFocus
            Drag.active: ma.drag.active
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction
            Drag.mimeData: ({"text/uri-list": gal.url(cell.path) + "\r\n", "text/plain": cell.path})
            Drag.imageSource: gal.url(cell.path)
            Drag.imageSourceSize: Qt.size(180, 112)
            Item { id: dragProxy }

            Rectangle {
                id: card
                anchors { fill: parent; margins: 6 }
                radius: t.r3
                color: cell.hot ? t.raised : Qt.alpha(t.ink, .03)
                border.width: cell.picked ? 2 : 0; border.color: Qt.alpha(t.accent, .7)
                scale: ma.pressed ? 0.98 : 1
                Behavior on color { ColorAnimation { duration: t.fast } }
                Behavior on scale { NumberAnimation { duration: t.fast; easing.type: Easing.OutQuart } }
                HoverHandler { id: hh }

                Rectangle {
                    id: thumbBox
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 5 }
                    height: parent.height - 44
                    color: Qt.alpha("black", .3); clip: true
                    Image {
                        id: thumb
                        anchors.fill: parent
                        source: gal.url(cell.path)
                        asynchronous: true; cache: true
                        sourceSize.width: 360
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: t.med } }
                    }
                    UiIcon { anchors.centerIn: parent; visible: thumb.status !== Image.Ready; name: thumb.status === Image.Error ? "circle-alert" : "image"; size: 20; color: t.ink4 }
                    // hover shade + actions
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 54
                        opacity: cell.hot ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: t.fast } }
                        gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: Qt.alpha("black", .6) } }
                    }
                }

                MouseArea {
                    id: ma
                    anchors.fill: parent
                    cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    drag.target: dragProxy
                    drag.threshold: 8
                    onClicked: { gal.sel = cell.index; gal.openPreview(cell.path) }
                    onDoubleClicked: shots.openFile(cell.path)
                }

                Row {
                    anchors { horizontalCenter: thumbBox.horizontalCenter; bottom: thumbBox.bottom; bottomMargin: 8 }
                    spacing: 4
                    opacity: cell.hot ? 1 : 0; enabled: cell.hot
                    Behavior on opacity { NumberAnimation { duration: t.fast } }
                    ClipOverlayButton { icon: "copy"; tip: "Copy image"; onClicked: gal.act("copy", cell.path) }
                    ClipOverlayButton { icon: "scan-text"; tip: gal.tools.ocr ? "Copy text (OCR)" : "Copy text — needs: " + gal.tools.ocrHint; onClicked: gal.act("ocr", cell.path) }
                    ClipOverlayButton { icon: "pencil"; tip: "Annotate" + (gal.tools.annotate ? " (" + gal.tools.annotate + ")" : ""); onClicked: gal.act("annotate", cell.path) }
                    ClipOverlayButton { icon: "sparkles"; tip: "Ask the assistant"; onClicked: gal.act("ai", cell.path) }
                    ClipOverlayButton { icon: "folder-open"; tip: "Show in folder"; onClicked: gal.act("folder", cell.path) }
                    ClipOverlayButton { icon: "trash-2"; tip: "Move to trash"; danger: true; confirm: true; onClicked: gal.act("trash", cell.path) }
                }

                Text {
                    anchors { left: parent.left; leftMargin: 10; right: agoT.left; rightMargin: 8; bottom: parent.bottom; bottomMargin: 13 }
                    text: cell.name; elide: Text.ElideMiddle; textFormat: Text.PlainText
                    color: cell.hot ? t.ink : t.ink2; font.pixelSize: t.fsSmall
                    Behavior on color { ColorAnimation { duration: t.fast } }
                }
                Text { id: agoT; anchors { right: parent.right; rightMargin: 10; bottom: parent.bottom; bottomMargin: 13 }
                       text: cell.ago; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
            }
        }
    }

    UiEmpty {
        visible: shotModel.count === 0
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 70 }
        icon: "image"; text: "No screenshots yet"
        hint: "Watching " + JSON.parse(shots.folders()).map(d => d.replace(/^\/home\/[^/]+/, "~")).join(" and ") + ". Press Print Screen, or take one from here."
        actionText: "Take screenshot"
        onAction: { win.hideWin(); shots.take() }
    }

    ClipPreview {
        id: pv
        parent: gal.overlayHost
        anchors.fill: parent
        z: 100
        gallery: gal
        model: shotModel
    }
}
