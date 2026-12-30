// Clipboard — Klipper history (search, ↑/↓ + Enter to copy, ✨ local writing tools) and the Screenshots gallery
// (grid, hover actions, drag out, preview with filmstrip). Only the visible sub-view refreshes.
import QtQuick

Item {
    id: page
    property bool active: false
    property string sub: "clip"
    property var visited: ({clip: true})
    onSubChanged: { const v = Object.assign({}, visited); v[sub] = true; visited = v }

    readonly property int clipCount: clipL.item ? clipL.item.count : 0
    readonly property int shotCount: shotL.item ? shotL.item.count : 0

    Component.onCompleted: {
        const d = shots.devStart()                          // dev renders: HUD_SHOTS_START=shots|preview|fakeclip
        if (d === "shots" || d === "preview") sub = "shots"
    }
    Connections { target: shots; function onOpenRequest() { page.sub = "shots" } }
    Connections {
        target: win
        function onFocusRequested(v) { if (v === "clipboard" && page.sub === "clip" && clipL.item) clipL.item.focusSearch() }
    }

    // ── header ──
    Item {
        id: head
        x: 36; y: 28
        width: page.width - 72; height: 58
        Column {
            anchors { left: parent.left; right: acts.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 6
            Text { text: "Clipboard"; color: t.ink; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
            Text {
                width: parent.width; elide: Text.ElideRight; color: t.ink3; font.pixelSize: t.fsBody
                text: page.sub === "clip"
                      ? (page.clipCount === 0 ? "History is empty" : page.clipCount + (page.clipCount === 1 ? " entry" : " entries") + " in history  ·  Enter copies · writing tools run locally")
                      : (page.shotCount === 0 ? "No screenshots yet" : page.shotCount + (page.shotCount === 1 ? " screenshot" : " screenshots") + "  ·  drag one out to attach it anywhere")
            }
        }
        Row {
            id: acts
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8
            UiButton { visible: page.sub === "clip" && page.clipCount > 0; text: "Clear all"; icon: "trash-2"; variant: "danger"; confirm: true
                       onClicked: { if (clipL.item) clipL.item.clearAll() } }
            UiButton { visible: page.sub === "shots"; text: "Folder"; icon: "folder-open"; variant: "ghost"; onClicked: shots.openFolder() }
            UiButton { visible: page.sub === "shots"; text: "Take screenshot"; icon: "camera"; variant: "primary"
                       onClicked: { win.hideWin(); shots.take() } }
        }
    }

    UiSegmented {
        id: seg
        anchors { left: head.left; top: head.bottom; topMargin: 18 }
        model: [["clip", "Clipboard", "clipboard"], ["shots", "Screenshots", "image"]]
        current: page.sub
        onPicked: (k) => page.sub = k
    }

    Item {
        id: body
        anchors { left: parent.left; right: parent.right; top: seg.bottom; bottom: parent.bottom; topMargin: 20 }
        Loader {
            id: clipL; anchors.fill: parent; visible: page.sub === "clip"; active: !!page.visited.clip
            source: "ClipHistory.qml"
            onLoaded: item.active = Qt.binding(() => page.active && page.sub === "clip")
        }
        Loader {
            id: shotL; anchors.fill: parent; visible: page.sub === "shots"; active: !!page.visited.shots
            source: "ClipShots.qml"
            onLoaded: { item.overlayHost = page; item.active = Qt.binding(() => page.active && page.sub === "shots") }
        }
    }
}
