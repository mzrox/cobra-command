// Segmented instrument meter (N cells). Filled cells take the tone; the last filled cell is brightest.
import QtQuick

Row {
    id: sm
    property real pct: 0
    property int cells: 24
    property color tone: t.ink2
    property int cellH: 8
    spacing: 2
    readonly property int filled: Math.round(Math.max(0, Math.min(100, pct)) / 100 * cells)
    Repeater {
        model: sm.cells
        Rectangle {
            required property int index
            width: Math.max(2, (sm.width - (sm.cells - 1) * sm.spacing) / sm.cells); height: sm.cellH; radius: 1
            color: index < sm.filled ? (index === sm.filled - 1 ? Qt.lighter(sm.tone, 1.15) : Qt.alpha(sm.tone, .75)) : Qt.alpha(t.ink, .07)
        }
    }
}
