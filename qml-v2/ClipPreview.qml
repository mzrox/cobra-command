// Screenshot preview overlay: large image, ←/→ (and wheel) to step, Esc to close, action bar and a filmstrip.
import QtQuick

Rectangle {
    id: pv
    property Item gallery
    property var model
    readonly property bool open: !!gallery && gallery.previewOpen
    readonly property int idx: open ? gallery.indexOf(gallery.previewPath) : -1
    readonly property var cur: idx >= 0 ? model.get(idx) : null
    visible: opacity > 0
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: t.med; easing.type: Easing.OutQuart } }
    color: t.surface
    radius: t.r4
    focus: open
    onIdxChanged: if (idx >= 0) strip.positionViewAtIndex(idx, ListView.Center)
    Keys.onShortcutOverride: (e) => { e.accepted = pv.open && (e.key === Qt.Key_Escape || e.key === Qt.Key_Left || e.key === Qt.Key_Right) }
    Keys.onEscapePressed: gallery.closePreview()
    Keys.onLeftPressed: gallery.step(-1)
    Keys.onRightPressed: gallery.step(1)
    MouseArea { anchors.fill: parent; enabled: pv.open; onClicked: pv.gallery.closePreview(); onWheel: (w) => pv.gallery.step(w.angleDelta.y > 0 ? -1 : 1) }

    // ── top bar ──
    Item {
        id: top
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 28; rightMargin: 20; topMargin: 20 }
        height: 36
        Row {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            spacing: 12
            Text { text: pv.idx >= 0 ? (pv.idx + 1) + " / " + pv.model.count : ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall
                   font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
            Text { text: pv.cur ? pv.cur.name : ""; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.Medium; textFormat: Text.PlainText
                   elide: Text.ElideMiddle; width: Math.min(implicitWidth, top.width - 320); anchors.verticalCenter: parent.verticalCenter }
            Text { text: pv.cur ? pv.cur.ago : ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 10
            UiKbd { keys: "← →"; anchors.verticalCenter: parent.verticalCenter }
            UiKbd { keys: "Esc"; anchors.verticalCenter: parent.verticalCenter }
            UiIconButton { icon: "x"; tip: "Close"; anchors.verticalCenter: parent.verticalCenter; onClicked: pv.gallery.closePreview() }
        }
    }

    // ── stage ──
    Item {
        id: stage
        anchors { left: parent.left; right: parent.right; top: top.bottom; bottom: bar.top; leftMargin: 76; rightMargin: 76; topMargin: 14; bottomMargin: 16 }
        Image {                                            // cached thumbnail while the big one decodes
            anchors.fill: parent
            source: pv.cur ? pv.gallery.url(pv.cur.path) : ""
            asynchronous: true; cache: true; sourceSize.width: 360
            fillMode: Image.PreserveAspectFit
            visible: big.status !== Image.Ready
        }
        Image {
            id: big
            anchors.fill: parent
            source: pv.open && pv.cur ? pv.gallery.url(pv.cur.path) : ""
            asynchronous: true; cache: false
            sourceSize: Qt.size(Math.max(1, stage.width), Math.max(1, stage.height))
            fillMode: Image.PreserveAspectFit
            smooth: true; mipmap: true
        }
        Rectangle {                                        // hairline frame around the painted image
            x: (parent.width - big.paintedWidth) / 2 - 1; y: (parent.height - big.paintedHeight) / 2 - 1
            width: big.paintedWidth + 2; height: big.paintedHeight + 2
            color: "transparent"; border.width: 1; border.color: t.line; visible: big.status === Image.Ready
        }
        MouseArea { x: (parent.width - big.paintedWidth) / 2; y: (parent.height - big.paintedHeight) / 2
                    width: big.paintedWidth; height: big.paintedHeight; onClicked: (m) => m.accepted = true; onDoubleClicked: shots.openFile(pv.gallery.previewPath) }
    }
    ClipOverlayButton { anchors { left: parent.left; leftMargin: 20; verticalCenter: stage.verticalCenter } box: 40; icon: "chevron-left"; tip: "Previous"
                        onClicked: pv.gallery.step(-1) }
    ClipOverlayButton { anchors { right: parent.right; rightMargin: 20; verticalCenter: stage.verticalCenter } box: 40; icon: "chevron-right"; tip: "Next"
                        onClicked: pv.gallery.step(1) }

    // ── actions + filmstrip ──
    Column {
        id: bar
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 18 }
        spacing: 14
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 6
            UiButton { size: "sm"; text: "Copy image"; icon: "copy"; onClicked: pv.gallery.act("copy", pv.gallery.previewPath) }
            UiButton { size: "sm"; text: "Copy text"; icon: "scan-text"; onClicked: pv.gallery.act("ocr", pv.gallery.previewPath) }
            UiButton { size: "sm"; text: "Annotate"; icon: "pencil"; onClicked: pv.gallery.act("annotate", pv.gallery.previewPath) }
            UiButton { size: "sm"; text: "Ask assistant"; icon: "sparkles"; onClicked: pv.gallery.act("ai", pv.gallery.previewPath) }
            UiButton { size: "sm"; text: "Show in folder"; icon: "folder-open"; variant: "ghost"; onClicked: pv.gallery.act("folder", pv.gallery.previewPath) }
            UiButton { size: "sm"; text: "Trash"; icon: "trash-2"; variant: "danger"; confirm: true
                       onClicked: { const p = pv.gallery.previewPath; pv.gallery.step(1); if (pv.gallery.previewPath === p) pv.gallery.previewPath = ""; pv.gallery.act("trash", p) } }
        }
        ListView {
            id: strip
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(contentWidth, parent.width - 56); height: 58
            orientation: ListView.Horizontal
            spacing: 6; clip: true
            model: pv.open ? pv.model : null
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                id: fc
                required property string path
                required property int index
                readonly property bool cur: index === pv.idx
                width: 92; height: 58; radius: t.r2
                color: Qt.alpha("black", .3)
                Image { anchors { fill: parent; margins: 3 } source: pv.gallery.url(fc.path); asynchronous: true; cache: true; sourceSize.width: 360
                        fillMode: Image.PreserveAspectCrop; opacity: fc.cur ? 1 : fh.hovered ? .85 : .5
                        Behavior on opacity { NumberAnimation { duration: t.fast } } }
                Rectangle { anchors.fill: parent; radius: t.r2; color: "transparent"; border.width: fc.cur ? 2 : 1
                            border.color: fc.cur ? t.accent : fh.hovered ? t.lineStrong : t.line }
                HoverHandler { id: fh; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; onClicked: pv.gallery.previewPath = fc.path }
            }
        }
    }
}
