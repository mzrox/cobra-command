// ME → CV: the current CV (stored in the locker, tag "cv") · older versions · encrypted "About me" summary.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

RowLayout {
    id: cv
    property bool active: false
    property var meta: ({})
    signal edit(var row)
    readonly property var cur: (meta.cv || []).length ? meta.cv[0] : null
    function g(cp) { return String.fromCodePoint(cp) }
    spacing: 14

    ListModel { id: hist }
    function reload() {
        const old = (meta.cv || []).slice(1)
        if (hist_hh.hovered) MS.patch(hist, old, "id"); else MS.sync(hist, old, "id")
    }
    onMetaChanged: { reload(); if (!about.dirty && !about.activeFocus) about.load() }
    onActiveChanged: { if (active) { reload(); about.load() } else about.flush() }
    Connections { target: docs; function onAboutReady(t) { if (!about.dirty && !about.activeFocus) about.load() } }

    component Big: Rectangle {                               // labelled pill button for the CV actions
        id: bb
        property int glyph
        property string text
        property bool filled: false
        signal clicked()
        width: 200; height: 36; radius: 18
        color: filled ? (bbMa.pressed ? c.accentPress : bb_hh.hovered ? c.accentHover : c.cyan)
                      : bbMa.pressed ? Qt.rgba(1, 1, 1, 0.12) : bb_hh.hovered ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(1, 1, 1, 0.03)
        border.width: filled ? 0 : 1; border.color: bb_hh.hovered ? Qt.rgba(1, 1, 1, 0.14) : c.line
        scale: bbMa.pressed ? 0.97 : 1
        Behavior on color { ColorAnimation { duration: 70 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Row {
            anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 10
            Text { text: String.fromCodePoint(bb.glyph); color: bb.filled ? "#03141a" : bb_hh.hovered ? c.cyan : c.soft; font.family: c.mono; font.pixelSize: 15
                   anchors.verticalCenter: parent.verticalCenter }
            Text { text: bb.text; color: bb.filled ? "#03141a" : bb_hh.hovered ? c.ice : c.soft; font.family: c.sans; font.pixelSize: 13
                   font.weight: bb.filled ? Font.DemiBold : Font.Medium; anchors.verticalCenter: parent.verticalCenter }
        }
        HoverHandler { id: bb_hh }
        MouseArea { id: bbMa; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: bb.clicked() }
    }

    // ── CV ──
    Panel {
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 12
        label: "CURRENT CV"; glyph: cv.g(0xF073B)

        Item {
            id: top
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 6; rightMargin: 6; topMargin: 2 }
            height: 330
            MeDocCard {
                id: cvCard
                visible: cv.cur !== null
                anchors { left: parent.left; top: parent.top }
                width: 250; height: 320
                d: cv.cur || ({})
                previewRatio: 0.66
                showDelete: false
                onEdit: cv.edit(d)
            }
            Column {
                visible: cv.cur !== null
                anchors { left: cvCard.right; leftMargin: 22; top: parent.top; topMargin: 4; right: parent.right }
                spacing: 9
                Text { width: parent.width; text: cv.cur ? cv.cur.title : ""; elide: Text.ElideRight; color: c.ice; font.family: c.sans; font.pixelSize: 18; font.weight: Font.DemiBold }
                Text { width: parent.width; text: cv.cur ? cv.cur.filename + "  ·  " + cv.cur.size : ""; elide: Text.ElideMiddle; color: c.muted; font.family: c.mono; font.pixelSize: 11 }
                Text { text: cv.cur ? "set " + cv.cur.added + ((meta.cv || []).length > 1 ? "  ·  " + ((meta.cv || []).length - 1) + " older version(s)" : "") : ""
                       color: c.faint; font.family: c.mono; font.pixelSize: 11 }
                Item { width: 1; height: 6 }
                Big { glyph: 0xF03CC; text: "Open"; filled: true; onClicked: docs.open(cv.cur.id) }
                Big { glyph: 0xF018F; text: "Copy file"; onClicked: docs.copyFile(cv.cur.id) }
                Big { glyph: 0xF01DA; text: "Save a copy as…"; onClicked: docs.saveAs(cv.cur.id) }
                Big { glyph: 0xF0450; text: "Replace…"; onClicked: docs.pickAdd(false, "cv", "work") }
                Text { width: parent.width; wrapMode: Text.WordWrap; text: "Replacing keeps the old CV below as a previous version."
                       color: c.faint; font.family: c.sans; font.pixelSize: 11 }
            }
            Column {                                          // no CV yet
                visible: cv.cur === null
                anchors.centerIn: parent
                spacing: 14
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: cv.g(0xF073B); color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6)
                       font.family: c.mono; font.pixelSize: 54 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: meta.loaded ? "No CV set yet" : (meta.error || "opening the locker…")
                       color: c.soft; font.family: c.sans; font.pixelSize: 15; font.weight: Font.DemiBold }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "pick a PDF or Word file — it's stored encrypted in the locker"
                       color: c.muted; font.family: c.sans; font.pixelSize: 12 }
                Big { anchors.horizontalCenter: parent.horizontalCenter; glyph: 0xF0415; text: "Set CV…"; filled: true; enabled: meta.loaded
                      onClicked: docs.pickAdd(false, "cv", "work") }
            }
        }

        Rectangle { id: sep; anchors { left: parent.left; right: parent.right; top: top.bottom; topMargin: 8 } height: 1; color: c.line }
        Row {
            id: hh
            anchors { left: parent.left; top: sep.bottom; leftMargin: 8; topMargin: 12 }
            spacing: 9
            Text { text: cv.g(0xF02DA); color: c.cyan; font.family: c.mono; font.pixelSize: 13 }
            Text { text: "VERSION HISTORY"; color: c.soft; font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 2.5 }
        }
        ListView {
            id: hlv
            anchors { left: parent.left; right: parent.right; top: hh.bottom; bottom: parent.bottom; topMargin: 10 }
            clip: true; spacing: 5
            model: hist
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ThinBar {}
            HoverHandler { id: hist_hh }
            delegate: Rectangle {
                id: hrow
                required property var model
                readonly property bool hot: hrow_hh.hovered
                width: hlv.width - 10; height: 44; radius: 10
                color: hot ? c.raised : Qt.rgba(1, 1, 1, 0.02)
                border.width: 1; border.color: hot ? Qt.rgba(1, 1, 1, 0.10) : c.line
                Behavior on color { ColorAnimation { duration: 70 } }
                HoverHandler { id: hrow_hh }
                Text { id: hg; anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                       text: cv.g(hrow.model.kind === "pdf" ? 0xF0225 : 0xF0219); color: c.muted; font.family: c.mono; font.pixelSize: 16 }
                Column {
                    anchors { left: hg.right; leftMargin: 10; right: hacts.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    Text { width: parent.width; text: hrow.model.title; elide: Text.ElideRight; color: c.soft; font.family: c.sans; font.pixelSize: 13 }
                    Text { width: parent.width; text: hrow.model.filename + "  ·  " + hrow.model.size + "  ·  " + hrow.model.added; elide: Text.ElideRight
                           color: c.faint; font.family: c.mono; font.pixelSize: 10 }
                }
                Row {
                    id: hacts
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    spacing: 2
                    opacity: hrow.hot ? 1 : 0.5
                    Behavior on opacity { NumberAnimation { duration: 80 } }
                    MeIBtn { glyph: 0xF03CC; tip: "Open"; onClicked: docs.open(hrow.model.id) }
                    MeIBtn { glyph: 0xF01DA; tip: "Save a copy as…"; onClicked: docs.saveAs(hrow.model.id) }
                    MeIBtn { glyph: 0xF04CE; tip: "Make this the current CV"; onClicked: docs.setTag(hrow.model.id, "cv") }
                    MeIBtn { glyph: 0xF01B4; danger: true; confirm: true; tip: "Delete this version"; onClicked: docs.delete(hrow.model.id) }
                }
            }
            Text { visible: hist.count === 0; anchors { left: parent.left; top: parent.top; leftMargin: 10; topMargin: 4 }
                   text: "older CVs appear here when you replace the current one"; color: c.faint; font.family: c.mono; font.pixelSize: 11 }
        }
    }

    // ── About me ──
    Panel {
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 9
        label: "ABOUT ME"; glyph: cv.g(0xF0004)
        Text {
            id: aboutHint
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 6; rightMargin: 6 }
            wrapMode: Text.WordWrap; lineHeight: 1.3
            text: "A short summary — who you are, what you do, skills, links. Stored encrypted; the AI can use it later for cover letters and bios."
            color: c.muted; font.family: c.sans; font.pixelSize: 12
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: aboutHint.bottom; bottom: saved.top; topMargin: 12; bottomMargin: 8 }
            radius: 10; color: c.base; border.width: 1
            border.color: about.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.55) : c.line
            Behavior on border.color { ColorAnimation { duration: 140 } }
            ScrollView {
                anchors { fill: parent; margins: 4 }
                ScrollBar.vertical: ThinBar {}
                TextArea {
                    id: about
                    property bool dirty: false
                    property bool loading: false
                    function load() { loading = true; text = docs.about(); loading = false; dirty = false }
                    function flush() { if (dirty) { docs.saveAbout(text); dirty = false } }
                    enabled: meta.loaded
                    color: c.ice; font.family: c.sans; font.pixelSize: 14; wrapMode: TextArea.Wrap
                    placeholderText: meta.loaded ? "e.g. Full-stack developer — WordPress, Astro, Python. 5 years of client work…" : "locker not open"
                    placeholderTextColor: c.faint
                    selectionColor: c.cyan; selectedTextColor: "#03141a"; background: null
                    onTextChanged: if (!loading) { dirty = true; saveT.restart() }
                    onActiveFocusChanged: if (!activeFocus) flush()
                    Timer { id: saveT; interval: 900; onTriggered: about.flush() }
                }
            }
        }
        Text {
            id: saved
            anchors { left: parent.left; bottom: parent.bottom; leftMargin: 6; bottomMargin: 2 }
            text: about.dirty ? "editing…" : cv.g(0xF033E) + "  saved encrypted"
            color: about.dirty ? c.muted : c.faint; font.family: c.mono; font.pixelSize: 11
        }
    }
}
