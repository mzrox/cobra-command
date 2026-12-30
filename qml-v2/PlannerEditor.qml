// Planner: calm writing surface — markdown highlighting (pim.highlightThemed), a ~72ch measure centred in the pane,
// thin scrollbar. Edits mark `dirty` and autosave after 700 ms through save(text); flush() writes now.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: pe
    property alias text: ta.text
    property alias area: ta
    property string placeholder: ""
    property bool mono: false
    property int measure: 660                              // text column max width (~72ch)
    property bool highlight: true
    property bool dirty: false
    property bool readOnly: false
    signal save(string text)
    function flush() { if (dirty) { dirty = false; saveT.stop(); save(ta.text) } }
    function setText(s) { saveT.stop(); dirty = false; ta.text = s }       // load without marking dirty
    function touch() { dirty = true; saveT.restart() }                // a related field changed (e.g. snippet name)
    function focusEnd() { ta.cursorPosition = ta.length; ta.forceActiveFocus() }
    function insert(s) { ta.forceActiveFocus(); ta.insert(ta.cursorPosition, s); touch() }
    Timer { id: saveT; interval: 700; onTriggered: pe.flush() }

    C.ScrollView {
        id: sv
        anchors.fill: parent
        clip: true
        C.ScrollBar.vertical: UiScrollBar { parent: sv; x: sv.width - width; y: 0; height: sv.height }
        C.ScrollBar.horizontal.policy: C.ScrollBar.AlwaysOff
        Component.onCompleted: { contentItem.boundsBehavior = Flickable.StopAtBounds; contentItem.flickDeceleration = 2600 }
        C.TextArea {
            id: ta
            readonly property real side: Math.max(18, (sv.width - pe.measure) / 2)
            width: sv.width
            background: null
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            readOnly: pe.readOnly
            color: t.ink
            font.family: pe.mono ? t.mono : t.sans
            font.pixelSize: pe.mono ? t.fsBody : t.fsHeading + 1
            placeholderText: pe.placeholder; placeholderTextColor: t.ink4
            selectionColor: Qt.alpha(t.accent, .40); selectedTextColor: t.ink
            leftPadding: side; rightPadding: side; topPadding: 6; bottomPadding: 40
            selectByMouse: true
            onTextChanged: if (activeFocus) { pe.dirty = true; saveT.restart() }
            Component.onCompleted: if (pe.highlight) pim.highlightThemed(ta.textDocument, JSON.stringify(
                {head: String(t.ink), mark: String(t.accent), done: String(t.ink4), strong: String(t.ink), code: String(t.warning), link: String(t.info), quote: String(t.ink3)}))
        }
    }
}
