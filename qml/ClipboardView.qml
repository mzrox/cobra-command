// Clipboard history (Klipper). Click = copy back · ✨ = AI writing tools on that entry.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Item {
    id: cv
    property bool active: false
    property string mode: "clip"                                   // clip | shots — only the visible one refreshes
    property string lastJson: ""
    ListModel { id: clips }
    function reload() { sys.clipboardAsync() }                     // history arrives via onClipboardReady
    Connections {
        target: sys
        function onClipboardReady(json) {
            if (json === cv.lastJson) return                       // unchanged: touch nothing
            cv.lastJson = json
            MS.sync(clips, JSON.parse(json).map(s => ({clip: s})), "clip")
        }
    }
    Connections { target: shots; function onOpenRequest() { cv.mode = "shots" } }
    Component.onCompleted: if (shots.devStart() !== "") mode = "shots"
    onActiveChanged: { if (active) reload(); else aiMenu.close() }   // once (keeps the count right); polling only while visible
    onModeChanged: { aiMenu.close(); if (active && mode === "clip") reload() }   // the ✨ menu never floats over another tab
    Timer { interval: 2500; running: cv.active && cv.mode === "clip"; repeat: true; onTriggered: cv.reload() }

    // sub-tabs: Clipboard · Screenshots — actions for the visible one on the right
    Item {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 30
        Segmented {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            model: [["clip", "CLIPBOARD", "⧉"], ["shots", "SCREENSHOTS", 0xF02E9]]
            current: cv.mode
            counts: ({clip: clips.count, shots: gallery.count})
            onPicked: (k) => cv.mode = k
        }
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 6
            Btn { visible: cv.mode === "clip" && clips.count > 0; text: "Clear all"; glyph: "✕"; danger: true; confirm: true
                  onClicked: { sys.clearClipboardAsync(); win.say("clipboard history cleared") } }
            Btn { visible: cv.mode === "shots"; glyph: String.fromCodePoint(0xF0770); text: "Folder"; onClicked: shots.openFolder() }
            Btn { visible: cv.mode === "shots"; active: true; glyph: String.fromCodePoint(0xF0100); text: "Take screenshot"; onClicked: gallery.take() }
        }
    }

    Panel {
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: 12 }

        ShotGallery {
            id: gallery
            anchors.fill: parent
            visible: cv.mode === "shots"
            active: cv.active && cv.mode === "shots"
        }

        ListView {
            id: lv
            anchors.fill: parent
            visible: cv.mode === "clip"
            clip: true; spacing: 4
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
            model: clips
            ScrollBar.vertical: ThinBar {}
            add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } }
            displaced: Transition {
                NumberAnimation { properties: "x,y"; duration: 180; easing.type: Easing.OutCubic }
                NumberAnimation { property: "opacity"; to: 1; duration: 160 }
            }
            delegate: Rectangle {
                id: crow
                required property string clip
                required property int index
                readonly property bool first: index === 0
                width: lv.width - (lv.ScrollBar.vertical.visible ? 12 : 0); height: Math.min(ct.implicitHeight, 54) + 22; radius: 10
                color: cma.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.12) : cma_hh.hovered ? c.raised : first ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.05) : "transparent"
                border.width: 1; border.color: first ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.25) : cma_hh.hovered ? c.line : "transparent"
                Behavior on color { ColorAnimation { duration: 70 } }
                Behavior on border.color { ColorAnimation { duration: 70 } }
                Text { id: num; anchors { left: parent.left; leftMargin: 14; top: parent.top; topMargin: 11 }
                       text: crow.first ? "now" : crow.index; width: 30; color: crow.first ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 11 }
                Text {
                    id: ct
                    anchors { left: num.right; leftMargin: 10; right: parent.right; rightMargin: 96; top: parent.top; topMargin: 11 }
                    text: crow.clip; textFormat: Text.PlainText
                    color: cma_hh.hovered ? c.ice : c.soft; font.family: c.mono; font.pixelSize: 12
                    wrapMode: Text.WrapAnywhere; maximumLineCount: 3; elide: Text.ElideRight
                }
                Text { id: hintT; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                       text: "copy"; opacity: cma_hh.hovered ? 1 : 0; color: c.cyan; font.family: c.mono; font.pixelSize: 11
                       Behavior on opacity { NumberAnimation { duration: 110 } } }
                HoverHandler { id: cma_hh }
                MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { sys.copy(crow.clip); win.say("⧉  copied"); reloadSoon.restart() } }
                Rectangle {                                        // ✨ AI writing tools for this entry
                    id: spark
                    readonly property bool menuHere: aiMenu.opened && aiMenu.row === crow.index
                    anchors { right: hintT.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    width: 26; height: 26; radius: 13
                    opacity: cma_hh.hovered || sMa_hh.hovered || menuHere ? 1 : 0
                    visible: opacity > 0
                    color: sMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.26) : sMa_hh.hovered || menuHere ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.15) : Qt.rgba(1, 1, 1, 0.03)
                    border.width: 1; border.color: sMa_hh.hovered || menuHere ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : c.line
                    scale: sMa.pressed ? 0.92 : 1
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on color { ColorAnimation { duration: 70 } }
                    Behavior on border.color { ColorAnimation { duration: 70 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                    Text { anchors.centerIn: parent; text: "✨"; font.pixelSize: 12 }
                    HoverHandler { id: sMa_hh }
                    MouseArea { id: sMa; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: aiMenu.openFor(spark, crow.clip, crow.index) }
                    ToolTip.visible: sMa_hh.hovered && !spark.menuHere; ToolTip.delay: 600; ToolTip.text: "AI writing tools (local)"
                }
            }
            Timer { id: reloadSoon; interval: 400; onTriggered: cv.reload() }
            Empty { visible: lv.count === 0; text: "clipboard history is empty\ncopy something and it shows up here" }
        }

    }

    // compact ✨ menu — runs the same writing tools as `fix …` in the bar; the result streams into the output panel
    Popup {
        id: aiMenu
        property string text: ""
        property int row: -1
        function openFor(btn, txt, i) {
            text = txt; row = i
            const p = btn.mapToItem(parent, 0, 0)
            x = Math.max(0, p.x + btn.width - width)
            y = p.y + btn.height + 6 + implicitHeight > parent.height ? p.y - implicitHeight - 6 : p.y + btn.height + 6
            open()
        }
        padding: 5
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: row = -1
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 110 } }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 90 } }
        background: Rectangle { radius: 11; color: c.raised; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.10) }
        contentItem: Column {
            spacing: 2
            Repeater {
                model: [["fix", "Fix", "✓"], ["rewrite", "Rewrite", "✎"], ["short", "Shorter", "↧"], ["sum", "Summarize", "≡"], ["translate", "Translate", "⇄"]]
                Rectangle {
                    id: mi
                    required property var modelData
                    width: 150; height: 30; radius: 8
                    color: miMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.18) : miMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
                    scale: miMa.pressed ? 0.97 : 1
                    Behavior on color { ColorAnimation { duration: 70 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                    Text { id: mg; anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter } width: 16
                           text: mi.modelData[2]; color: c.cyan; font.family: c.mono; font.pixelSize: 13 }
                    Text { anchors { left: mg.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                           text: mi.modelData[1]; color: miMa_hh.hovered ? c.ice : c.soft; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium
                           Behavior on color { ColorAnimation { duration: 70 } } }
                    HoverHandler { id: miMa_hh }
                    MouseArea { id: miMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { const t = aiMenu.text; aiMenu.close(); search.aiText(mi.modelData[0], t); win.say("✨  " + mi.modelData[1].toLowerCase() + " — writing locally…") } }
                }
            }
        }
    }
}
