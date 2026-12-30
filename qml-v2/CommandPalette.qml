// Command palette (Meta+Space / Ctrl+K): input, grouped results, detail/preview, action hints.
import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Effects

Item {
    id: pal
    property bool open: false
    property alias text: q.text
    visible: open || panel.opacity > 0
    z: 30

    function show(s) {
        open = true
        search.warm()                                      // clients · payments · documents ready before the first keystroke
        if (s !== undefined && s !== null && s !== q.text) q.text = s
        if (q.text.trim() === "") suggest()
        q.forceActiveFocus()
        if (/→\s*$/.test(q.text)) { q.deselect(); q.cursorPosition = q.text.length }      // "shot → ": keep the prefix, type after it
        else q.selectAll()
    }
    // empty palette → "Suggested for you" (features.py): drop any in-flight query results, then show tips
    function suggest() { win.gen = win.gen + 1; win.results = JSON.parse(search.suggestions()); win.sel = 0 }
    function close() { open = false; win.outText = ""; win.armedKey = "" }
    function setText(s) { q.text = s; q.cursorPosition = s.length; q.forceActiveFocus() }
    function back() {
        if (win.outText !== "") win.outText = ""
        else if (q.text !== "") q.text = ""
        else close()
    }

    readonly property var cur: win.results[win.sel] || null
    property string pvFor: ""
    property var pv: ({})
    property int pvToken: 0
    onCurChanged: { const want = cur && cur.preview ? JSON.stringify(cur) : ""; if (want === pvFor) return; pvFor = want; pv = ({}); pvTimer.restart() }
    Timer { id: pvTimer; interval: 60; onTriggered: if (pal.pvFor !== "") pal.pvToken = search.previewAsync(pal.pvFor) }
    Connections {
        target: search
        function onPreviewReady() { if (pal.pvFor !== "") pal.pvToken = search.previewAsync(pal.pvFor) }
        function onPreviewData(tok, json) { if (tok === pal.pvToken) pal.pv = JSON.parse(json) }
    }
    readonly property bool showDetail: win.outText !== "" || (cur !== null && (cur.preview || cur.kind === "calc"))

    // backdrop
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha("black", pal.open ? .45 : 0)
        Behavior on color { ColorAnimation { duration: t.slow } }
        MouseArea { anchors.fill: parent; enabled: pal.open; onClicked: pal.close() }
    }

    Item {
        id: panel
        width: Math.min(parent.width - 80, pal.showDetail ? 960 : 720)
        height: Math.min(parent.height - 120, 560)
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.11 + (pal.open ? 0 : 8)
        opacity: pal.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
        Behavior on y { NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
        Behavior on width { enabled: !cfg.reduceMotion; NumberAnimation { duration: t.med; easing.type: Easing.OutQuart } }

        RectangularShadow { anchors.fill: box; radius: box.radius; blur: 48; offset.y: 18; color: Qt.alpha("black", .55) }
        Rectangle {
            id: box
            anchors.fill: parent
            radius: t.r4 + 2; color: t.overlay; border.width: 1; border.color: t.lineStrong
            clip: true
            MouseArea { anchors.fill: parent }                      // swallow clicks so the backdrop doesn't close it
            UiBrackets { tone: Qt.alpha(t.accent, .55); len: 12; inset: 6 }

            // input
            Item {
                id: head
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 58
                UiIcon { id: sic; name: win.outText !== "" ? "sparkles" : "search"; size: 18; color: pal.open && q.activeFocus ? t.accent : t.ink3
                         anchors { left: parent.left; leftMargin: 20; verticalCenter: parent.verticalCenter } }
                C.TextField {
                    id: q
                    objectName: "q"
                    anchors { left: sic.right; leftMargin: 14; right: hk.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    background: null; padding: 0
                    color: t.ink; font.pixelSize: 17; font.family: t.sans
                    placeholderTextColor: t.ink3
                    placeholderText: win.view === "organize" ? "Add a task, r 10m tea, n note — or search anything"
                                                             : "Search apps, files, commands… or @ to ask the assistant"
                    selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                    onTextChanged: {
                        if (text !== "" && !pal.open) pal.open = true
                        win.sel = 0; win.armedKey = ""
                        if (text.trim() === "") pal.suggest(); else win.gen = search.query(text)
                    }
                    Keys.onDownPressed: if (win.results.length) win.sel = (win.sel + 1) % win.results.length
                    Keys.onUpPressed: if (win.results.length) win.sel = (win.sel - 1 + win.results.length) % win.results.length
                    Keys.onTabPressed: {
                        const it = win.results[win.sel]
                        if (it && it.complete) { text = it.complete; cursorPosition = text.length }
                        else if (win.results.length) win.sel = (win.sel + 1) % win.results.length
                    }
                    Keys.onPressed: (e) => {
                        if (e.key === Qt.Key_PageDown) { win.sel = Math.min(win.results.length - 1, win.sel + 8); e.accepted = true }
                        else if (e.key === Qt.Key_PageUp) { win.sel = Math.max(0, win.sel - 8); e.accepted = true }
                        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                            win.runSel((e.modifiers & Qt.ControlModifier) ? "ctrl" : (e.modifiers & Qt.ShiftModifier) ? "alt" : ""); e.accepted = true
                        } else if (e.key === Qt.Key_C && (e.modifiers & Qt.ControlModifier) && selectedText === "" && win.outText !== "") {
                            sys.copy(win.outText); win.say("Copied"); e.accepted = true
                        } else if (e.key === Qt.Key_C && (e.modifiers & Qt.ControlModifier) && selectedText === "" && win.results[win.sel]) {
                            const it = win.results[win.sel]
                            sys.copy(it.action.path || it.action.text || it.action.url || it.title); win.say("Copied"); e.accepted = true
                        }
                    }
                }
                UiKbd { id: hk; keys: "Esc"; anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter } }
                UiDivider { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } }
                Rectangle {                                        // signal line: lights up under the input while typing
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                    height: 1; width: q.text !== "" ? parent.width * 0.6 : parent.width * 0.18
                    Behavior on width { enabled: !cfg.reduceMotion; NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "transparent" } GradientStop { position: 0.5; color: t.accent } GradientStop { position: 1; color: "transparent" } }
                }
            }

            // results
            ListView {
                id: list
                anchors { left: parent.left; top: head.bottom; bottom: foot.top; topMargin: 6; bottomMargin: 6; leftMargin: 8 }
                width: pal.showDetail ? Math.min(420, box.width * 0.46) : box.width - 16
                clip: true; spacing: 1
                boundsBehavior: Flickable.StopAtBounds
                model: win.results
                currentIndex: win.sel
                highlightMoveDuration: 0
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                C.ScrollBar.vertical: UiScrollBar {}
                section.property: "group"
                section.delegate: Item {
                    required property string section
                    width: list.width; height: 30
                    Text { text: section; color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium
                           anchors { left: parent.left; leftMargin: 12; bottom: parent.bottom; bottomMargin: 6 } }
                }
                delegate: UiRow {
                    id: rr
                    required property var modelData
                    required property int index
                    width: list.width - 12
                    selected: index === win.sel
                    title: modelData.title || ""
                    subtitle: modelData.sub || ""
                    mono: modelData.kind === "calc" || modelData.kind === "shell"
                    meta: index === win.sel ? "" : (modelData.kind === "app" ? "App" : modelData.kind === "window" ? "Window" : "")
                    lead: [
                        Image {
                            anchors.centerIn: parent; width: 20; height: 20
                            visible: !!rr.modelData.icon && status === Image.Ready
                            source: rr.modelData.icon ? "image://icon/" + rr.modelData.icon : ""
                            sourceSize: Qt.size(40, 40); asynchronous: true; cache: true
                        },
                        UiIcon {
                            anchors.centerIn: parent; size: 16
                            visible: !rr.modelData.icon || parent.children[0].status !== Image.Ready
                            color: rr.selected ? t.accent : t.ink3
                            name: ({calc: "calculator", ai: "sparkles", file: "file", folder: "folder", web: "globe", help: "circle-help",
                                    capture: "plus", window: "app-window", project: "folder-git-2", clip: "clipboard", emoji: "smile",
                                    shell: "terminal", setting: "settings-2", info: "info"})[rr.modelData.kind] || "chevron-right"
                        }
                    ]
                    UiKbd { visible: rr.selected; keys: "↵" }
                    onClicked: (m) => { win.sel = index; win.runSel(false) }
                    onRightClicked: { win.sel = index; win.runSel(true) }
                }
                UiEmpty {
                    anchors.centerIn: parent
                    visible: list.count === 0 && win.outText === ""
                    icon: q.text === "" ? "command" : "search-x"
                    text: q.text === "" ? "Type to search everything" : "No matches"
                    hint: q.text === "" ? "Apps, files, windows, projects, clipboard, emoji — or ask “can you …?” to find a feature"
                                        : "Try fewer words, or @ " + q.text + " to ask the assistant"
                }
            }

            // detail: AI output or preview
            Rectangle {
                id: detail
                visible: pal.showDetail
                anchors { left: list.right; leftMargin: 8; right: parent.right; top: head.bottom; bottom: foot.top; margins: 8 }
                radius: t.r3; color: Qt.alpha(t.ink, .03)
                Flickable {
                    id: dfl
                    anchors.fill: parent; anchors.margins: 18
                    contentHeight: dcol.height; clip: true; boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: UiScrollBar {}
                    Column {
                        id: dcol
                        width: dfl.width - 8; spacing: 12
                        // assistant / shell output
                        Text { visible: win.outText !== ""; width: parent.width; text: win.outTitle; color: t.accent
                               font.pixelSize: t.fsSmall; font.weight: Font.Medium; elide: Text.ElideRight }
                        TextEdit { visible: win.outText !== ""; width: parent.width; text: win.outText; color: t.ink
                                   readOnly: true; selectByMouse: true; wrapMode: Text.Wrap; textFormat: TextEdit.MarkdownText
                                   font.pixelSize: t.fsBody; selectionColor: Qt.alpha(t.accent, .45) }
                        // preview of the selected result
                        Text { visible: win.outText === "" && pal.cur !== null; width: parent.width
                               text: pal.cur ? pal.cur.title : ""; color: t.ink; wrapMode: Text.Wrap; maximumLineCount: 4; elide: Text.ElideRight
                               font.family: pal.cur && pal.cur.kind === "calc" ? t.mono : t.sans
                               font.pixelSize: pal.cur && pal.cur.kind === "calc" ? 30 : 18; font.weight: Font.DemiBold }
                        Text { visible: win.outText === "" && pal.cur !== null && (pal.cur.sub || "") !== ""; width: parent.width
                               text: pal.cur ? pal.cur.sub : ""; color: t.ink3; wrapMode: Text.Wrap; font.pixelSize: t.fsBody }
                        Rectangle { visible: win.outText === "" && !!pal.pv.color; width: parent.width; height: 90; radius: t.r3; color: pal.pv.color || "transparent" }
                        Image { visible: win.outText === "" && !!pal.pv.image; width: parent.width; height: Math.min(260, implicitHeight)
                                source: pal.pv.image || ""; fillMode: Image.PreserveAspectFit; asynchronous: true; sourceSize.width: 600 }
                        Repeater {
                            model: win.outText === "" ? [["Path", pal.pv.path], ["Size", pal.pv.size], ["Modified", pal.pv.modified], ["Remote", pal.pv.remote]].filter(r => !!r[1]) : []
                            Row {
                                required property var modelData
                                width: dcol.width; spacing: 12
                                Text { width: 72; text: modelData[0]; color: t.ink3; font.pixelSize: t.fsSmall }
                                Text { width: parent.width - 84; text: modelData[1]; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; wrapMode: Text.WrapAnywhere }
                            }
                        }
                        Rectangle {
                            visible: win.outText === "" && !!pal.pv.text
                            width: parent.width; height: Math.min(300, pvt.implicitHeight + 24); radius: t.r2; color: Qt.alpha(t.ink, .04); clip: true
                            Text { id: pvt; anchors { fill: parent; margins: 12 } text: pal.pv.text || ""; color: t.ink2; textFormat: Text.PlainText
                                   font.family: t.mono; font.pixelSize: t.fsSmall; wrapMode: Text.WrapAnywhere }
                        }
                    }
                }
            }

            // footer hints
            Item {
                id: foot
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 40
                UiDivider { anchors { left: parent.left; right: parent.right; top: parent.top } }
                Row {
                    anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                    spacing: 18
                    Repeater {
                        model: [["↵", pal.cur && pal.cur.action && pal.cur.action.label ? pal.cur.action.label : "Open"],
                                ["⇧ ↵", pal.cur && pal.cur.alt ? pal.cur.alt.label : ""], ["Ctrl ↵", pal.cur && pal.cur.ctrl ? pal.cur.ctrl.label : ""],
                                ["Tab", pal.cur && pal.cur.complete ? "Complete" : ""]].filter(h => h[1] !== "")
                        Row {
                            required property var modelData
                            spacing: 6
                            UiKbd { keys: modelData[0]; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: modelData[1]; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                }
                Text { anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                       text: win.results.length ? win.results.length + " results" : "help shows every command"
                       color: t.ink4; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
            }
        }
    }
}
