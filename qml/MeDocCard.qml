// One locker document as a card: thumbnail (decrypted in memory) · title · chips · meta · actions.
// Actions sit in a fixed row; hover only changes colour/opacity, never layout.
import QtQuick
import QtQuick.Controls.Basic

Rectangle {
    id: card
    property var d: ({})                  // a docs.list() row
    property bool compact: false          // portfolio strip: no thumbnail
    property real previewRatio: 0.46
    property bool showDelete: true
    property string extraTip: ""
    property int extraGlyph: 0
    signal edit()
    signal extra()
    readonly property bool hot: card_hh.hovered
    property string thumbUrl: ""
    function g(cp) { return String.fromCodePoint(cp) }
    function kindGlyph(k) { return k === "pdf" ? 0xF0225 : k === "image" ? 0xF021F : k === "doc" ? 0xF0219 : k === "sheet" ? 0xF021B : 0xF0214 }
    function loadThumb() { if (d && d.thumb && !compact) thumbUrl = docs.thumb(d.id) }
    onDChanged: loadThumb()
    Component.onCompleted: loadThumb()
    Connections { target: docs; function onThumbReady(i) { if (card.d && i === card.d.id) card.thumbUrl = docs.thumb(i) } }

    radius: 12
    color: hot ? c.raised : Qt.rgba(1, 1, 1, 0.02)
    border.width: 1
    border.color: d.expState === "expired" ? Qt.rgba(1, 0.3, 0.43, 0.45) : hot ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35) : c.line
    clip: true
    Behavior on color { ColorAnimation { duration: 75 } }
    Behavior on border.color { ColorAnimation { duration: 75 } }
    HoverHandler { id: card_hh }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; onDoubleClicked: docs.open(card.d.id) }

    // ── preview ──
    Rectangle {
        id: prev
        visible: !card.compact
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
        height: card.compact ? 0 : Math.round(card.height * card.previewRatio)
        radius: 8
        color: c.base
        clip: true
        Image {
            id: img
            anchors.fill: parent
            source: card.thumbUrl
            visible: status === Image.Ready
            fillMode: Image.PreserveAspectCrop
            verticalAlignment: Image.AlignTop
            asynchronous: true; cache: false; smooth: true
            opacity: card.hot ? 1 : 0.88
            Behavior on opacity { NumberAnimation { duration: 90 } }
        }
        Column {
            anchors.centerIn: parent
            visible: !img.visible
            spacing: 6
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: card.g(card.kindGlyph(card.d.kind || ""))
                   color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.75); font.family: c.mono; font.pixelSize: 38 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: card.d.ext || ""; color: c.muted; font.family: c.mono; font.pixelSize: 11; font.letterSpacing: 2 }
        }
        Rectangle {                                          // lock badge: stored encrypted
            anchors { right: parent.right; top: parent.top; margins: 6 }
            width: 22; height: 22; radius: 11
            color: Qt.rgba(0.03, 0.04, 0.06, 0.72)
            Text { anchors.centerIn: parent; text: card.g(0xF033E); color: c.green; font.family: c.mono; font.pixelSize: 11 }
        }
    }

    // ── text ──
    Column {
        id: info
        anchors { left: parent.left; right: parent.right; top: card.compact ? parent.top : prev.bottom; leftMargin: 12; rightMargin: 12
                  topMargin: card.compact ? 10 : 9 }
        spacing: 5
        Row {
            width: parent.width
            spacing: 7
            Text { visible: card.compact; text: card.g(card.kindGlyph(card.d.kind || "")); color: c.cyan; font.family: c.mono; font.pixelSize: 15
                   anchors.verticalCenter: parent.verticalCenter }
            Text {
                width: parent.width - (card.compact ? 22 : 0)
                text: card.d.title || ""; elide: Text.ElideRight
                color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Row {
            spacing: 6
            Chip { text: card.d.catLabel || ""; height: 18; tint: c.cyan; visible: !card.compact }
            Chip {
                visible: (card.d.expiry || "") !== ""
                height: 18
                tint: card.d.expState === "expired" ? c.red : card.d.expState === "soon" ? c.amber : c.green
                text: card.d.expState === "expired" ? "expired " + card.d.expiryLabel
                    : card.d.expState === "soon" ? card.d.days + " d left" : "exp " + card.d.expiryLabel
            }
        }
        Text {
            width: parent.width
            text: (card.d.ext || "") + "  ·  " + (card.d.size || "") + "  ·  " + (card.d.added || "")
            elide: Text.ElideRight; color: c.muted; font.family: c.mono; font.pixelSize: 10
        }
    }

    // ── actions (always laid out; brighter on hover) ──
    Row {
        id: acts
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 8; bottomMargin: 8 }
        spacing: 2
        opacity: card.hot ? 1 : 0.55
        Behavior on opacity { NumberAnimation { duration: 80 } }
        MeIBtn { glyph: 0xF03CC; tip: "Open (decrypts a temporary copy · removed after 10 min)"; onClicked: docs.open(card.d.id) }
        MeIBtn { glyph: 0xF0770; tip: "Show the temporary copy in the folder"; onClicked: docs.reveal(card.d.id) }
        MeIBtn { glyph: 0xF018F; tip: "Copy file to the clipboard"; onClicked: docs.copyFile(card.d.id) }
        MeIBtn { glyph: 0xF01DA; tip: "Save a decrypted copy as…"; onClicked: docs.saveAs(card.d.id) }
        MeIBtn { glyph: 0xF03EB; tip: "Rename / edit details"; onClicked: card.edit() }
        MeIBtn { visible: card.extraGlyph !== 0; glyph: card.extraGlyph || 0xF0214; tip: card.extraTip; onClicked: card.extra() }
    }
    MeIBtn {
        visible: card.showDelete
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 8; bottomMargin: 8 }
        opacity: card.hot || armed ? 1 : 0.55
        glyph: 0xF01B4; danger: true; confirm: true; tip: "Delete from the locker (overwrites the encrypted file)"
        onClicked: docs.delete(card.d.id)
    }
}
