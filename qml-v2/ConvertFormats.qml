// Convert: everything a file can become, in groups. One click picks it.
import QtQuick

UiPop {
    id: fp
    property var pg
    property string fid: ""
    property var groups: []
    readonly property var f: pg.byId[fid] || null
    readonly property string cur: f ? f.to : ""
    readonly property int alike: f ? pg.waiting.filter(x => x.kind === f.kind).length : 0       // waiting files of the same kind
    property bool all: true
    readonly property var plural: ({image: "pictures", video: "videos", audio: "sound files", doc: "documents", sheet: "spreadsheets", slide: "slide decks", pdf: "PDFs", archive: "archives", subs: "subtitle files", font: "fonts"})
    width: 348
    function openFor(id, item) { fid = id; groups = JSON.parse(conv.formats(id)); openAt(item) }
    contentItem: Column {
        spacing: 12
        Repeater {
            model: fp.groups
            Column {
                id: g
                required property var modelData
                width: parent.width; spacing: 7
                Text { text: g.modelData[0]; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
                Flow {
                    width: parent.width; spacing: 6
                    Repeater {
                        model: g.modelData[1]
                        Rectangle {
                            id: ch
                            required property string modelData
                            readonly property bool sel: fp.cur === modelData
                            width: Math.max(56, tx.implicitWidth + 20); height: 30; radius: t.r2
                            color: sel ? Qt.alpha(t.accent, .18) : hh.hovered ? Qt.alpha(t.ink, .10) : Qt.alpha(t.ink, .045)
                            Behavior on color { ColorAnimation { duration: t.fast } }
                            Text { id: tx; anchors.centerIn: parent; text: ch.modelData.toUpperCase(); color: ch.sel ? t.accent : t.ink; font.family: t.mono; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
                            HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
                            MouseArea { anchors.fill: parent; onClicked: { conv.setTo(fp.fid, ch.modelData, fp.all && fp.alike > 1 && g.modelData[0] !== "Same format, smaller"); fp.close() } }
                        }
                    }
                }
            }
        }
        Item {
            visible: fp.alike > 1; width: parent.width; height: 26
            Text { anchors.verticalCenter: parent.verticalCenter; text: "For all " + fp.alike + " " + (fp.f ? fp.plural[fp.f.kind] : ""); color: t.ink2; font.pixelSize: t.fsBody }
            UiToggle { anchors { right: parent.right; verticalCenter: parent.verticalCenter } on: fp.all; onToggled: fp.all = !fp.all }
        }
    }
}
