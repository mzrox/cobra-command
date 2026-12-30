// Instrument readout: label, mono tabular value (+unit), optional sub line and meter.
import QtQuick

Column {
    id: ro
    property string label: ""
    property string value: "—"
    property string unit: ""
    property string sub: ""
    property real pct: -1                                  // 0..100 shows a meter
    property color tone: t.ink2
    property int valueSize: t.fsReadout
    spacing: 6
    Text { text: ro.label; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall }
    Row {
        spacing: 4
        Text { text: ro.value; color: t.ink; font.family: t.mono; font.pixelSize: ro.valueSize; font.weight: Font.Medium; font.features: { "tnum": 1 } }
        Text { visible: ro.unit !== ""; text: ro.unit; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.baseline: parent.children[0].baseline }
    }
    UiSegMeter { visible: ro.pct >= 0; width: ro.width; pct: ro.pct; tone: ro.tone; cells: 20; cellH: 6 }
    Text { visible: ro.sub !== ""; width: ro.width; text: ro.sub; color: t.ink3; elide: Text.ElideRight; font.family: t.sans; font.pixelSize: t.fsSmall }
}
