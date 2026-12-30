// Convert: drop files, pick a format, press Convert. Each file is a row that goes ready → working → done. Backend: convert.py (`conv`), all local.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: cv
    property bool active: false
    readonly property int pad: 36
    property var s: ({items: [], quality: "normal", max: 0, dest: "", destName: "", busy: 0})
    property var byId: ({})
    readonly property string ids: s.items.map(x => x.id).join(",")      // rows are rebuilt only when files come or go
    readonly property var waiting: s.items.filter(x => x.state === "ready" || x.state === "failed")
    readonly property int ready: waiting.length
    readonly property int done: s.items.filter(x => x.state === "done").length
    readonly property bool empty: s.items.length === 0
    // options only appear for files they change
    readonly property bool hasQ: waiting.some(x => ["image", "video", "audio", "pdf"].indexOf(x.kind) >= 0 || ["png", "jpg", "webp"].indexOf(x.to) >= 0)
    readonly property bool hasMax: waiting.some(x => x.kind === "image" || x.kind === "video" || ["png", "jpg", "webp", "tiff"].indexOf(x.to) >= 0)
    readonly property var qName: ({small: "Smaller files", normal: "Balanced", best: "Best quality"})

    function reload() { const n = JSON.parse(conv.state()), m = {}; for (const x of n.items) m[x.id] = x; byId = m; s = n }
    onActiveChanged: { conv.seen(active); if (active) reload(); else { fmt.close(); opt.close(); dM.close() } }
    Component.onCompleted: reload()
    Connections { target: conv; enabled: cv.active; function onChanged() { cv.reload() } }
    Shortcut { enabled: cv.active; sequence: "Ctrl+O"; onActivated: conv.pick() }
    Shortcut { enabled: cv.active; sequence: "Ctrl+V"; onActivated: if (!conv.paste()) win.say("copy some files first, then paste them here") }
    Shortcut { enabled: cv.active && cv.ready > 0; sequences: ["Ctrl+Return", "Ctrl+Enter"]; onActivated: conv.start("") }

    // ── header ──
    Item {
        id: head
        x: cv.pad; y: 28; width: cv.width - cv.pad * 2; height: 40
        Text { id: h1; anchors.verticalCenter: parent.verticalCenter; text: "Convert"; color: t.ink; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
        Text { anchors { left: h1.right; leftMargin: 14; baseline: h1.baseline } visible: !cv.empty; color: t.ink3; font.pixelSize: t.fsBody
               text: cv.s.items.length + (cv.s.items.length === 1 ? " file" : " files") + (cv.done > 0 ? "  ·  " + cv.done + " done" : "") }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 8; visible: !cv.empty
            UiButton { visible: cv.done > 0 && cv.s.busy === 0; text: "Clear finished"; variant: "ghost"; onClicked: conv.clearDone() }
            UiButton { text: "Add files"; icon: "plus"; onClicked: conv.pick() }
        }
    }

    // ── nothing yet ──
    Rectangle {
        visible: cv.empty
        anchors { left: head.left; right: head.right; top: head.bottom; topMargin: 22 } height: Math.min(380, cv.height - 130); radius: t.r4
        color: da.containsDrag ? Qt.alpha(t.accent, .08) : dz.hovered ? Qt.alpha(t.ink, .04) : Qt.alpha(t.ink, .025)
        border.width: 1; border.color: da.containsDrag ? t.accent : dz.hovered ? t.lineStrong : t.line
        Behavior on color { ColorAnimation { duration: t.fast } }
        HoverHandler { id: dz; cursorShape: Qt.PointingHandCursor }
        MouseArea { anchors.fill: parent; onClicked: conv.pick() }
        Column {
            anchors.centerIn: parent; spacing: 14; width: Math.min(parent.width - 60, 460)
            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 64; height: 64; radius: 32; color: Qt.alpha(t.accent, .10); border.width: 1; border.color: Qt.alpha(t.accent, .3)
                        UiIcon { anchors.centerIn: parent; name: "replace"; size: 26; color: t.accent } }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Drop files here"; color: t.ink; font.pixelSize: 20; font.weight: Font.DemiBold; font.letterSpacing: -0.2 }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeight: 1.35; color: t.ink2; font.pixelSize: t.fsBody
                   text: "Pictures, video, music, documents, spreadsheets, slides, PDFs, e-books, subtitles and archives. Nothing leaves this laptop." }
            UiButton { anchors.horizontalCenter: parent.horizontalCenter; text: "Choose files"; icon: "folder-open"; variant: "primary"; size: "lg"; onClicked: conv.pick() }
        }
    }

    // ── what to do with them ──
    Item {
        id: bar
        visible: !cv.empty && (cv.ready > 0 || cv.s.busy > 0)
        anchors { left: head.left; right: head.right; top: head.bottom; topMargin: 18 } height: visible ? 40 : 0
        Row {
            anchors.verticalCenter: parent.verticalCenter; spacing: 8
            UiButton { id: optB; visible: cv.hasQ; text: cv.qName[cv.s.quality] + (cv.s.max && cv.hasMax ? "  ·  " + cv.s.max + " px" : ""); icon: "sliders-horizontal"; variant: "ghost"; onClicked: opt.openAt(optB) }
            UiButton { id: dB; visible: cv.ready > 0; text: cv.s.dest === "" ? "Next to the original" : "Into " + cv.s.destName; icon: "folder-down"; variant: "ghost"; onClicked: dM.openAt(dB) }
        }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 8
            UiButton { visible: cv.s.busy > 0; text: "Stop"; icon: "x"; variant: "ghost"; size: "lg"; onClicked: conv.cancelAll() }
            UiButton { visible: cv.ready > 0; text: cv.ready === 1 ? "Convert" : "Convert " + cv.ready + " files"; icon: "arrow-right"; variant: "primary"; size: "lg"; onClicked: conv.start("") }
        }
    }
    ListView {
        id: lv
        visible: !cv.empty
        anchors { left: head.left; right: head.right; top: bar.visible ? bar.bottom : head.bottom; topMargin: 16; bottom: parent.bottom }
        model: cv.ids === "" ? [] : cv.ids.split(","); clip: true; spacing: 8; boundsBehavior: Flickable.StopAtBounds; bottomMargin: 24
        C.ScrollBar.vertical: UiScrollBar {}
        delegate: ConvertRow { required property string modelData; width: lv.width; pg: cv; f: cv.byId[modelData] || null }
    }
    DropArea {
        id: da
        anchors.fill: parent; enabled: cv.active
        onEntered: (e) => { if (!e.hasUrls) e.accepted = false }
        onDropped: (e) => { if (e.hasUrls) conv.add(JSON.stringify(e.urls.map(u => String(u)))) }
        Rectangle { anchors { fill: parent; margins: 12 } visible: da.containsDrag && !cv.empty; radius: t.r4; color: Qt.alpha(t.bg, .82); border.width: 1; border.color: t.accent
                    Text { anchors.centerIn: parent; text: "Drop to add"; color: t.ink; font.pixelSize: t.fsTitle; font.weight: Font.DemiBold } }
    }

    // ── choosers ──
    function pickFormat(id, item) { fmt.openFor(id, item) }
    ConvertFormats { id: fmt; pg: cv }
    UiPop {
        id: opt
        width: 330
        contentItem: Column {
            spacing: 12
            Text { text: "Quality"; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
            UiSegmented { width: parent.width; model: [["small", "Smaller"], ["normal", "Balanced"], ["best", "Best"]]; current: cv.s.quality; onPicked: (k) => conv.setOpt("quality", k) }
            Text { visible: cv.hasMax; text: "Longest side, for pictures and video"; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium; topPadding: 4 }
            UiSegmented { visible: cv.hasMax; width: parent.width; model: [["0", "As it is"], ["3840", "3840"], ["1920", "1920"], ["1280", "1280"], ["640", "640"]]; current: String(cv.s.max); onPicked: (k) => conv.setOpt("max", k) }
        }
    }
    UiMenu {
        id: dM; width: 240
        items: [{text: "Next to the original", icon: "folder", action: ""}].concat(cv.s.dest !== "" ? [{text: cv.s.destName, icon: "folder-check", action: "keep"}] : []).concat([{text: "Choose a folder…", icon: "folder-open", action: "pick"}])
        onTriggered: (k) => { if (k === "pick") conv.pickDest(); else if (k === "") conv.setOpt("dest", "") }
    }
}
