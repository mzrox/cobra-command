// One locker document as a grid card: preview (thumbnail decrypted in memory) · title · meta · expiry · hover actions.
// Hover only changes colour/opacity — never layout.
import QtQuick

Rectangle {
    id: card
    property var d: ({})                                   // a docs.list() row
    property bool selected: false
    signal edit()
    signal picked()
    readonly property bool hot: hh.hovered
    property string thumbUrl: ""
    function kindIcon(k) { return k === "pdf" ? "file-text" : k === "image" ? "image" : k === "doc" ? "file-type" : k === "sheet" ? "file-spreadsheet" : k === "text" ? "file-text" : "file" }
    function loadThumb() { thumbUrl = d && d.thumb ? docs.thumb(d.id) : "" }
    onDChanged: loadThumb()
    Component.onCompleted: loadThumb()
    Connections { target: docs; function onThumbReady(i) { if (card.d && i === card.d.id) card.thumbUrl = docs.thumb(i) } }

    radius: t.r3
    color: selected ? Qt.alpha(t.accent, .10) : hot ? Qt.alpha(t.ink, .055) : Qt.alpha(t.ink, .028)
    Behavior on color { ColorAnimation { duration: t.fast } }
    HoverHandler { id: hh }
    MouseArea { anchors.fill: parent; onClicked: card.picked(); onDoubleClicked: docs.open(card.d.id) }

    // ── preview ──
    Rectangle {
        id: prev
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
        height: Math.round(card.height * 0.5)
        radius: t.r2; color: Qt.alpha(t.ink, .035); clip: true
        Image {
            id: img
            anchors.fill: parent
            source: card.thumbUrl
            visible: status === Image.Ready
            fillMode: Image.PreserveAspectCrop; verticalAlignment: Image.AlignTop
            asynchronous: true; cache: false; smooth: true
            opacity: card.hot ? 1 : 0.86
            Behavior on opacity { NumberAnimation { duration: t.fast } }
        }
        Column {
            anchors.centerIn: parent; visible: !img.visible; spacing: 8
            UiIcon { anchors.horizontalCenter: parent.horizontalCenter; name: card.kindIcon(card.d.kind || ""); size: 30; color: t.ink4 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: card.d.ext || ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
        }
        Rectangle {                                            // stored encrypted
            anchors { right: parent.right; top: parent.top; margins: 6 }
            width: 22; height: 22; radius: 11; color: Qt.alpha(t.bg, .78)
            UiIcon { anchors.centerIn: parent; name: "lock"; size: 11; color: t.ink2 }
        }
    }

    // ── text ──
    Column {
        anchors { left: parent.left; right: parent.right; top: prev.bottom; leftMargin: 12; rightMargin: 12; topMargin: 10 }
        spacing: 4
        Text { width: parent.width; text: card.d.title || ""; elide: Text.ElideRight; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium }
        Text { width: parent.width; elide: Text.ElideRight; color: t.ink3; font.pixelSize: t.fsSmall
               text: (card.d.catLabel || "") + "  ·  " + (card.d.ext || "") + "  ·  " + (card.d.size || "") }
        Item { width: 1; height: 2 }
        UiBadge {
            visible: (card.d.expiry || "") !== ""
            tone: card.d.expState === "expired" ? "danger" : card.d.expState === "soon" ? "warning" : "neutral"
            icon: card.d.expState === "expired" ? "circle-alert" : card.d.expState === "soon" ? "hourglass" : "calendar-clock"
            text: card.d.expState === "expired" ? "Expired " + card.d.expiryLabel : card.d.expState === "soon" ? card.d.days + " days left" : "Expires " + card.d.expiryLabel
        }
        Text { visible: (card.d.expiry || "") === ""; height: 20; verticalAlignment: Text.AlignVCenter
               text: "added " + (card.d.added || ""); color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
    }

    // ── actions (always laid out; fade in on hover / selection) ──
    Row {
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 6; bottomMargin: 6 }
        spacing: 0
        opacity: card.hot || card.selected ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: t.fast } }
        UiIconButton { icon: "external-link"; box: 28; iconSize: 15; tip: "Open (a temporary decrypted copy, removed after 10 min)"; onClicked: docs.open(card.d.id) }
        UiIconButton { icon: "folder-open"; box: 28; iconSize: 15; tip: "Show the temporary copy in its folder"; onClicked: docs.reveal(card.d.id) }
        UiIconButton { icon: "copy"; box: 28; iconSize: 15; tip: "Copy (paste it in Dolphin, a chat or an email)"; onClicked: docs.copyFile(card.d.id) }
        UiIconButton { icon: "download"; box: 28; iconSize: 15; tip: "Save a decrypted copy as…"; onClicked: docs.saveAs(card.d.id) }
        UiIconButton { icon: "pencil"; box: 28; iconSize: 15; tip: "Rename and edit details"; onClicked: card.edit() }
    }
    MeConfirmButton {
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 6; bottomMargin: 6 }
        opacity: card.hot || card.selected || armed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: t.fast } }
        tip: "Delete from the locker (overwrites the encrypted file)"
        onConfirmed: docs.delete(card.d.id)
    }
}
