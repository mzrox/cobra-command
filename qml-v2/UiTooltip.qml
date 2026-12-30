// Lightweight tooltip chip shown below (or above) its target after a delay; never covers the cursor area.
import QtQuick

Item {
    id: tt
    property Item target: parent
    property string text: ""
    property bool shown: false
    property bool above: false
    z: 1000
    visible: false
    Timer { id: delay; interval: 550; onTriggered: tt.visible = tt.shown && tt.text !== "" }
    onShownChanged: { if (shown) delay.restart(); else { delay.stop(); visible = false } }
    width: chip.width; height: chip.height
    x: target ? Math.round((target.width - width) / 2) : 0
    y: target ? (above ? -height - 6 : target.height + 6) : 0
    Rectangle {
        id: chip
        width: lbl.implicitWidth + 16; height: 24; radius: t.r1
        color: t.overlay; border.width: 1; border.color: t.lineStrong
        Text { id: lbl; anchors.centerIn: parent; text: tt.text; color: t.ink2; font.family: t.sans; font.pixelSize: t.fsSmall }
    }
}
