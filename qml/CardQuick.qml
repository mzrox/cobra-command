// Home card: quick toggles, volume/brightness sliders, scenes.
import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    label: "QUICK"; glyph: home.g(0xF0493)
    Column {
        anchors.fill: parent
        anchors.margins: 4
        spacing: 14
        Grid {
            id: tiles
            width: parent.width
            columns: 2; spacing: 8
            readonly property real tw: (width - spacing) / 2
            function flip(name) { win.say("…"); sys.toggleAsync(name) }
            Tile { width: tiles.tw; height: 52; glyph: home.g(win.tog.wifi ? 0xF05A9 : 0xF05AA); label: "Wi-Fi"; sub: win.tog.wifi ? (win.tog.ssid || "on") : "off"; on: !!win.tog.wifi; onClicked: tiles.flip("wifi") }
            Tile { width: tiles.tw; height: 52; glyph: home.g(win.tog.bt ? 0xF00AF : 0xF00B2); label: "Bluetooth"; sub: win.tog.bt ? "on" : "off"; on: !!win.tog.bt; avail: win.tog.btAvail !== false; onClicked: tiles.flip("bt") }
            Tile { width: tiles.tw; height: 52; glyph: home.g(win.tog.dnd ? 0xF009B : 0xF009A); label: "Do not disturb"; sub: win.tog.dnd ? "on" : "off"; on: !!win.tog.dnd; onClicked: tiles.flip("dnd") }
            Tile { width: tiles.tw; height: 52; glyph: home.g(0xF0594); label: "Night light"; sub: win.tog.night ? "warm" : "off"; on: !!win.tog.night; avail: win.tog.nightAvail !== false; onClicked: tiles.flip("night") }
            Tile { width: tiles.tw; height: 52; glyph: home.g(0xF0176); label: "Caffeine"; sub: win.tog.caffeine ? "staying awake" : "off"; on: !!win.tog.caffeine; onClicked: tiles.flip("caffeine") }
            Tile { width: tiles.tw; height: 52; glyph: home.g(0xF0FFD); label: "Screenshot"; sub: "select area"; onClicked: { win.hideWin(); search.run(JSON.stringify({key: "act:shot", action: {type: "spawn", arg: ["spectacle", "-r"]}}), false) } }
        }
        HSlider {
            width: parent.width
            glyph: home.g(win.audio.muted ? 0xF075F : 0xF057E)
            value: win.audio.vol; dim: win.audio.muted
            onMoved: (v) => { sys.setVolumeAsync(v); win.audio = {vol: v, muted: false} }
            onGlyphClicked: sys.toggleMuteAsync()
        }
        HSlider {
            width: parent.width
            visible: win.bright >= 0
            glyph: home.g(0xF00DF)
            value: win.bright
            onMoved: (v) => { sys.setBrightnessAsync(v); win.bright = v }
        }
        Text { text: "SCENES"; color: c.faint; font.family: c.mono; font.pixelSize: 10; font.letterSpacing: 2; topPadding: 2 }
        Flow {
            width: parent.width; spacing: 6
            Repeater {
                model: home.scenes
                Rectangle {
                    required property var modelData
                    width: sl.implicitWidth + 22; height: 28; radius: 14
                    color: sma.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.24) : sma_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.14) : Qt.rgba(1, 1, 1, 0.03)
                    border.width: 1; border.color: sma_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : c.line
                    scale: sma.pressed ? 0.95 : 1
                    Behavior on color { ColorAnimation { duration: 70 } }
                    Behavior on border.color { ColorAnimation { duration: 70 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                    Text { id: sl; anchors.centerIn: parent; text: parent.modelData.title.replace(" mode", "")
                           color: sma_hh.hovered ? c.cyan : c.soft; font.family: c.sans; font.pixelSize: 12 }
                    HoverHandler { id: sma_hh }
                    MouseArea {
                        id: sma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const res = search.runMode(JSON.stringify(parent.modelData), "")
                            if (res === "hide") win.hideWin()
                            sys.pollAsync()
                        }
                    }
                    ToolTip.visible: sma_hh.hovered; ToolTip.delay: 500; ToolTip.text: modelData.sub
                }
            }
        }
    }
}
