// Lucide icon by name. Colour/size like text: UiIcon { name: "search"; size: 16; color: t.ink2 }
import QtQuick
import "Glyphs.js" as G

Text {
    property string name: "circle"
    property int size: 16
    text: String.fromCodePoint(G.map[name] || G.map["circle-help"] || 0x3f)
    font.family: t.icons
    font.pixelSize: size
    color: t.ink2
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    renderType: Text.QtRendering
}
