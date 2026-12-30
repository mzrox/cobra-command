// Home card: lock / sleep / log out / restart / off.
import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    Row {
        id: pw
        anchors.fill: parent
        spacing: 6
        readonly property real bw: (width - spacing * 4) / 5
        Btn { width: pw.bw; fontSize: 11; glyph: home.g(0xF033E); text: "Lock"; onClicked: { win.hideWin(); sys.power("lock") } }
        Btn { width: pw.bw; fontSize: 11; glyph: home.g(0xF04B2); text: "Sleep"; onClicked: { win.hideWin(); sys.power("sleep") } }
        Btn { width: pw.bw; fontSize: 11; glyph: home.g(0xF0343); text: "Log out"; danger: true; confirm: true; onClicked: sys.power("logout") }
        Btn { width: pw.bw; fontSize: 11; glyph: home.g(0xF0709); text: "Restart"; danger: true; confirm: true; onClicked: sys.power("reboot") }
        Btn { width: pw.bw; fontSize: 11; glyph: home.g(0xF0425); text: "Off"; danger: true; confirm: true; onClicked: sys.power("shutdown") }
    }
}
