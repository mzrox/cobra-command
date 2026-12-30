// Home card: now playing (MPRIS) — art, title, transport, progress.
import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    label: "NOW PLAYING"; glyph: home.g(0xF075A)
    action: win.media.ok ? (win.media.app || "") : ""
    actionTip: "switch to " + (win.media.app || "the player")
    onActionClicked: {                                   // jump to the player's window
        search.run(JSON.stringify({key: "np:focus", action: {type: "steps", label: "", steps: [{do: "focus_window", match: win.media.app}]}}), false)
        win.hideWin()
    }
    Item {
        anchors.fill: parent
        visible: win.media.ok
        Item {
            id: artBox
            width: 112; height: 112
            anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
            Rectangle { anchors.fill: parent; radius: 12; color: c.raised
                        Text { anchors.centerIn: parent; text: home.g(0xF075A); color: c.faint; font.family: c.mono; font.pixelSize: 36 } }
            Image { id: art; anchors.fill: parent; source: win.media.art || ""; fillMode: Image.PreserveAspectCrop
                    asynchronous: true; visible: false; sourceSize: Qt.size(240, 240) }
            Rectangle { id: artMask; anchors.fill: parent; radius: 12; visible: false; layer.enabled: true }
            MultiEffect { anchors.fill: parent; source: art; maskEnabled: true; maskSource: artMask; visible: art.status === Image.Ready }
        }
        Column {
            anchors { left: artBox.right; leftMargin: 16; right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            spacing: 6
            Text { width: parent.width; text: win.media.title || "—"; color: c.ice; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 15; font.weight: Font.DemiBold }
            Text { width: parent.width; text: win.media.artist || ""; color: c.soft; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 12 }
            Item { width: 1; height: 4 }
            Row {
                spacing: 8
                Repeater {                       // static model: buttons are not rebuilt on every poll
                    model: ["Previous", "PlayPause", "Next"]
                    Rectangle {
                        id: mb
                        required property string modelData
                        required property int index
                        readonly property int cp: index === 0 ? 0xF04AE : index === 2 ? 0xF04AD : win.media.status === "Playing" ? 0xF03E4 : 0xF040A
                        width: index === 1 ? 42 : 34; height: width; radius: width / 2
                        color: index === 1 ? (mma.pressed ? c.accentPress : mma_hh.hovered ? c.accentHover : c.cyan)
                             : mma.pressed ? Qt.rgba(1, 1, 1, 0.12) : mma_hh.hovered ? c.raised : "transparent"
                        scale: mma.pressed ? 0.9 : 1
                        Behavior on color { ColorAnimation { duration: 70 } }
                        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                        Text { anchors.centerIn: parent; text: String.fromCodePoint(mb.cp); font.family: c.mono; font.pixelSize: mb.index === 1 ? 20 : 17
                               color: mb.index === 1 ? "#03141a" : mma_hh.hovered ? c.ice : c.soft }
                        HoverHandler { id: mma_hh }
                        MouseArea { id: mma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: sys.mediaAsync(mb.modelData) }
                    }
                }
            }
            Rectangle {
                width: parent.width; height: 3; radius: 1.5; color: Qt.rgba(1, 1, 1, 0.06)
                visible: (win.media.length || 0) > 0
                Rectangle { height: 3; radius: 1.5; color: c.cyan; width: parent.width * Math.min(1, (win.media.pos || 0) / Math.max(1, win.media.length || 1)) }
            }
        }
    }
    Empty { visible: !win.media.ok; text: "nothing playing" }
}
