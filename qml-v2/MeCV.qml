// Me → CV: the current CV (locker document tagged "cv") with actions · version history · encrypted "About me" text.
import QtQuick
import QtQuick.Controls.Basic as C
import "MeSync.js" as MS

Item {
    id: cv
    property bool active: false
    property var meta: ({})
    signal edit(var row)
    readonly property var cur: (meta.cv || []).length ? meta.cv[0] : null
    property string thumbUrl: ""
    property string _thumbId: ""

    ListModel { id: hist }
    function reload() {
        const old = (meta.cv || []).slice(1)
        if (hh.hovered) MS.patch(hist, old, "id"); else MS.sync(hist, old, "id")
        if (!meta.loaded) { _thumbId = ""; thumbUrl = ""; return }       // locked: drop decrypted data from QML too
        const c = (meta.cv || []).length ? meta.cv[0] : null           // not `cur`: that binding may not have updated yet
        const id = c && c.thumb ? c.id : ""
        if (id !== _thumbId || thumbUrl === "") { _thumbId = id; thumbUrl = id ? docs.thumb(id) : "" }
    }
    onMetaChanged: { reload(); if (!about.dirty && !about.activeFocus) about.load() }
    onActiveChanged: { if (active) { reload(); about.load() } else about.flush() }
    Connections { target: docs; function onAboutReady(s) { if (!about.dirty && !about.activeFocus) about.load() }
                  function onThumbReady(i) { if (i === cv._thumbId) cv.thumbUrl = docs.thumb(i) } }
    Connections { target: win; function onFlushRequested() { about.flush() } }

    // ── left: current CV + versions ──
    Flickable {
        id: lf
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: Math.round(parent.width * 0.58)
        contentHeight: lcol.height + 16
        clip: true; boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: UiScrollBar {}
        Column {
            id: lcol
            width: lf.width - 12
            spacing: 14
            UiSection { width: parent.width; title: "Current CV" }

            Item {
                width: parent.width; height: cv.cur ? Math.max(prev.height, info.implicitHeight) : 240
                Rectangle {
                    id: prev
                    visible: cv.cur !== null
                    width: 172; height: 228; radius: t.r2; color: Qt.alpha(t.ink, .035); clip: true
                    Image { id: cimg; anchors.fill: parent; source: cv.thumbUrl; visible: status === Image.Ready; asynchronous: true; cache: false
                            fillMode: Image.PreserveAspectCrop; verticalAlignment: Image.AlignTop }
                    Column { anchors.centerIn: parent; visible: !cimg.visible; spacing: 8
                             UiIcon { anchors.horizontalCenter: parent.horizontalCenter; name: "file-text"; size: 34; color: t.ink4 }
                             Text { anchors.horizontalCenter: parent.horizontalCenter; text: cv.cur ? cv.cur.ext : ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro } }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onDoubleClicked: docs.open(cv.cur.id) }
                }
                UiBrackets { visible: cv.cur !== null; anchors.fill: prev; anchors.margins: -5; len: 10; tone: Qt.alpha(t.ink, .22) }
                Column {
                    id: info
                    visible: cv.cur !== null
                    anchors { left: prev.right; leftMargin: 26; right: parent.right; top: parent.top; topMargin: 2 }
                    spacing: 6
                    Text { width: parent.width; text: cv.cur ? cv.cur.title : ""; elide: Text.ElideRight; color: t.ink; font.pixelSize: t.fsTitle + 2; font.weight: Font.DemiBold }
                    Text { width: parent.width; text: cv.cur ? cv.cur.filename + "  ·  " + cv.cur.size : ""; elide: Text.ElideMiddle; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                    Flow { width: parent.width; spacing: 6
                           UiBadge { text: "Encrypted"; icon: "lock"; tone: "success" }
                           UiBadge { text: cv.cur ? "Set " + cv.cur.added : ""; icon: "calendar-clock" }
                           UiBadge { visible: (cv.meta.cv || []).length > 1; text: ((cv.meta.cv || []).length - 1) + " older"; icon: "history" } }
                    Item { width: 1; height: 10 }
                    UiButton { text: "Open CV"; icon: "external-link"; variant: "primary"; onClicked: docs.open(cv.cur.id) }
                    Item { width: 1; height: 2 }
                    Flow {
                        width: parent.width; spacing: 6
                        UiButton { text: "Copy file"; icon: "copy"; size: "sm"; onClicked: docs.copyFile(cv.cur.id) }
                        UiButton { text: "Save a copy as…"; icon: "download"; size: "sm"; onClicked: docs.saveAs(cv.cur.id) }
                        UiButton { text: "Edit details"; icon: "pencil"; size: "sm"; onClicked: cv.edit(cv.cur) }
                        UiButton { text: "Replace…"; icon: "file-up"; size: "sm"; onClicked: docs.pickAdd(false, "cv", "work") }
                        UiButton { text: "Show in folder"; icon: "folder-open"; size: "sm"; variant: "ghost"; onClicked: docs.reveal(cv.cur.id) }
                    }
                    Text { width: parent.width; topPadding: 6; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall
                           text: "Replacing keeps this one below as a previous version." }
                }
                UiEmpty {
                    visible: cv.cur === null
                    anchors.centerIn: parent
                    icon: cv.meta.loaded ? "file-badge" : cv.meta.error ? "circle-alert" : "loader-circle"
                    text: cv.meta.loaded ? "No CV yet" : (cv.meta.error || "Opening the locker…")
                    hint: cv.meta.loaded ? "Pick a PDF or Word file. It's stored encrypted in the locker and ready to copy, open or attach." : ""
                    actionText: cv.meta.loaded ? "Set CV…" : ""
                    onAction: docs.pickAdd(false, "cv", "work")
                }
            }

            Item { width: 1; height: 6 }
            UiSection { width: parent.width; title: "Version history"; count: hist.count ? String(hist.count) : "" }
            Column {
                id: hcol
                width: parent.width; spacing: 1
                HoverHandler { id: hh }
                Repeater {
                    model: hist
                    UiRow {
                        id: hr
                        required property var model
                        width: hcol.width
                        icon: hr.model.kind === "pdf" ? "file-text" : "file-type"
                        title: hr.model.title
                        subtitle: hr.model.filename + "  ·  " + hr.model.size
                        meta: hr.model.added
                        onDoubleClicked: docs.open(hr.model.id)
                        UiIconButton { icon: "external-link"; box: 28; iconSize: 15; tip: "Open"; onClicked: docs.open(hr.model.id) }
                        UiIconButton { icon: "download"; box: 28; iconSize: 15; tip: "Save a copy as…"; onClicked: docs.saveAs(hr.model.id) }
                        UiIconButton { icon: "star"; box: 28; iconSize: 15; tip: "Make this the current CV"; onClicked: docs.setTag(hr.model.id, "cv") }
                        MeConfirmButton { tip: "Delete this version"; onConfirmed: docs.delete(hr.model.id) }
                    }
                }
                Text { visible: hist.count === 0; leftPadding: 12; topPadding: 4
                       text: "Older CVs appear here when you replace the current one."; color: t.ink3; font.pixelSize: t.fsSmall }
            }
        }
    }

    // ── right: about me ──
    Column {
        id: rcol
        anchors { left: lf.right; leftMargin: 32; right: parent.right; top: parent.top; bottom: parent.bottom }
        spacing: 10
        UiSection { width: parent.width; title: "About me" }
        Text { id: ahint; width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.3; color: t.ink3; font.pixelSize: t.fsSmall
               text: "Who you are, what you do, skills and links. Stored encrypted; the assistant can use it for cover letters and bios." }
        Rectangle {
            width: parent.width; height: rcol.height - y - 30
            radius: t.r3
            color: about.activeFocus ? Qt.lighter(t.raised, 1.06) : t.raised
            border.width: 1; border.color: about.activeFocus ? Qt.alpha(t.accent, .55) : t.line
            Behavior on border.color { ColorAnimation { duration: t.fast } }
            C.ScrollView {
                anchors { fill: parent; margins: 2 }
                C.ScrollBar.vertical: UiScrollBar {}
                C.TextArea {
                    id: about
                    property bool dirty: false
                    property bool loading: false
                    function load() { loading = true; text = docs.about(); loading = false; dirty = false }
                    function flush() { if (dirty) { docs.saveAbout(text); dirty = false } }
                    enabled: !!cv.meta.loaded
                    color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody + 1; wrapMode: TextEdit.Wrap
                    leftPadding: 14; rightPadding: 14; topPadding: 12; bottomPadding: 12
                    placeholderText: cv.meta.loaded ? "e.g. Full-stack developer — WordPress, Astro, Python. Five years of client work…" : "Locker not open"
                    placeholderTextColor: t.ink3
                    selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink; background: null
                    onTextChanged: if (!loading) { dirty = true; saveT.restart() }
                    onActiveFocusChanged: if (!activeFocus) flush()
                    Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }
                    Keys.onEscapePressed: { about.flush(); cv.forceActiveFocus() }
                    Timer { id: saveT; interval: 900; onTriggered: about.flush() }
                }
            }
        }
        Row {
            spacing: 6; height: 18
            UiIcon { name: about.dirty ? "pencil" : "lock"; size: 12; color: about.dirty ? t.ink3 : t.success; anchors.verticalCenter: parent.verticalCenter }
            Text { text: about.dirty ? "Editing…" : "Saved encrypted"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter }
            Text { text: "·  " + about.text.trim().split(/\s+/).filter(w => w).length + " words"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                   anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
