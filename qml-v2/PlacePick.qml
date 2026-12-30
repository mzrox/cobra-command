// Picker for Settings › Places "Open when you arrive": every browser profile, then every app; type to filter.
import QtQuick
import QtQuick.Controls.Basic as C

UiPop {
    id: pk
    property var items: []
    property var cb: null
    readonly property var shown: { const q = fl.text.trim().toLowerCase(); return q ? items.filter(i => (i.name + " " + i.sub).toLowerCase().indexOf(q) >= 0) : items }
    width: 340
    function pickFor(list, item, done) { items = list; cb = done; fl.text = ""; openAt(item); fl.input.forceActiveFocus() }
    contentItem: Column {
        spacing: 8
        UiInput { id: fl; width: parent.width; h: 34; icon: "search"; placeholder: "Find a browser profile or app"
                  onAccepted: if (pk.shown.length) { pk.close(); pk.cb(pk.shown[0]) } }
        ListView {
            width: parent.width; height: Math.min(contentHeight, 320); clip: true
            model: pk.shown; boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: UiScrollBar {}
            delegate: UiRow {
                required property var modelData
                width: ListView.view.width; dense: true
                icon: modelData.kind === "browser" ? "globe" : "app-window"
                title: modelData.name; subtitle: modelData.sub
                onClicked: { pk.close(); pk.cb(modelData) }
            }
        }
        Text { visible: pk.shown.length === 0; text: "Nothing matches"; color: t.ink3; font.pixelSize: t.fsSmall }
    }
}
