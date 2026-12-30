// Instrument corner brackets: four 1px L-ticks at the corners of the parent (decorative, static).
import QtQuick

Item {
    id: br
    anchors.fill: parent
    property color tone: Qt.alpha(t.ink, .22)
    property int len: 10
    property int inset: 0
    Repeater {
        model: [[0, 0, 1, 1], [1, 0, -1, 1], [0, 1, 1, -1], [1, 1, -1, -1]]
        Item {
            required property var modelData
            x: modelData[0] ? br.width - br.len - br.inset : br.inset
            y: modelData[1] ? br.height - br.len - br.inset : br.inset
            width: br.len; height: br.len
            Rectangle { width: br.len; height: 1; color: br.tone; y: modelData[3] > 0 ? 0 : br.len - 1 }
            Rectangle { width: 1; height: br.len; color: br.tone; x: modelData[2] > 0 ? 0 : br.len - 1 }
        }
    }
}
