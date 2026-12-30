// Clients: files and screenshots — the client's Files block (all of them; a job's files say which job) or, with `jid`, one job's own files.
// Click opens; drop or "Add files" moves files in (the original is removed); paste adds a screenshot; hover → copy / save a copy / delete.
import QtQuick

Column {
    id: cf
    property var pg
    property string jid: ""                              // "" = the whole client
    property bool all: false
    readonly property var items: (cf.pg.d.files || []).filter(f => cf.jid === "" || f.job === cf.jid)
    readonly property int cols: Math.max(2, Math.floor((width + 8) / 138))
    readonly property int cap: cols * 2
    width: parent ? parent.width : 0; spacing: 8
    Flow {
        id: fl; visible: cf.items.length > 0; x: 4; width: parent.width - 8; spacing: 8
        Repeater {
            model: cf.items
            Rectangle {
                id: fr
                required property var modelData
                required property int index
                property string src: ""
                visible: cf.all || index < cf.cap
                width: Math.floor((fl.width - 8 * (cf.cols - 1)) / cf.cols); height: 104; radius: t.r2; clip: true
                color: Qt.alpha(t.ink, fhh.hovered ? .07 : .035)
                Component.onCompleted: if (modelData.thumb) src = clients.thumb(cf.pg.selId, modelData.id)
                Connections { target: clients; function onThumbReady(id) { if (id === fr.modelData.id) fr.src = clients.thumb(cf.pg.selId, id) } }
                HoverHandler { id: fhh; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; onClicked: clients.openFile(cf.pg.selId, fr.modelData.id) }
                Image { width: parent.width; height: 74; source: fr.src; fillMode: Image.PreserveAspectCrop; asynchronous: true; verticalAlignment: Image.AlignTop }
                UiIcon { visible: fr.src === ""; x: (parent.width - 22) / 2; y: 26; name: "file-text"; size: 22; color: t.ink3 }
                Rectangle {                                  // client view: which job it belongs to
                    visible: cf.jid === "" && !!fr.modelData.jobTitle
                    x: 6; y: 6; width: Math.min(jl.implicitWidth + 12, parent.width - 12); height: 18; radius: 9; color: Qt.alpha(t.bg, .82)
                    Text { id: jl; x: 6; width: parent.width - 12; anchors.verticalCenter: parent.verticalCenter; text: fr.modelData.jobTitle || ""
                           color: t.ink2; font.pixelSize: t.fsMicro; elide: Text.ElideRight }
                }
                Text { x: 8; y: 81; width: parent.width - 16 - (fhh.hovered ? 74 : 0); text: fr.modelData.name; color: t.ink2; font.pixelSize: t.fsMicro; elide: Text.ElideMiddle }
                UiIconButton { visible: fhh.hovered; icon: "copy"; tip: "Copy (paste it in Dolphin, a chat or an email)"; box: 24; iconSize: 13
                               anchors { right: parent.right; rightMargin: 54; bottom: parent.bottom; bottomMargin: 3 }
                               onClicked: clients.copyFile(cf.pg.selId, fr.modelData.id) }
                UiIconButton { visible: fhh.hovered; icon: "download"; tip: "Save a copy"; box: 24; iconSize: 13
                               anchors { right: parent.right; rightMargin: 28; bottom: parent.bottom; bottomMargin: 3 }
                               onClicked: clients.saveFileCopy(cf.pg.selId, fr.modelData.id) }
                WorkConfirmIcon { visible: fhh.hovered; label: "Delete file"; box: 24; iconSize: 13; anchors { right: parent.right; rightMargin: 4; bottom: parent.bottom; bottomMargin: 3 }
                                  onConfirmed: clients.deleteFile(cf.pg.selId, fr.modelData.id) }
            }
        }
    }
    Text { visible: cf.items.length === 0; x: 10; height: 30; verticalAlignment: Text.AlignVCenter
           text: cf.jid ? "No files for this job yet. Drop them anywhere here." : "Drop files anywhere on this page"; color: t.ink3; font.pixelSize: t.fsSmall }
    Row { spacing: 2
          UiButton { visible: cf.jid !== ""; text: "Add files"; icon: "paperclip"; size: "sm"; variant: "ghost"; onClicked: clients.pickJobFiles(cf.pg.selId, cf.jid) }
          UiButton { text: "Paste screenshot"; icon: "clipboard-paste"; size: "sm"; variant: "ghost"; onClicked: clients.pasteJobImage(cf.pg.selId, cf.jid) }
          UiButton { visible: cf.items.length > cf.cap; text: cf.all ? "Fewer" : "All " + cf.items.length; size: "sm"; variant: "ghost"; onClicked: cf.all = !cf.all } }
}
