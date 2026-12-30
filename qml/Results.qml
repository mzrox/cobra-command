// Search results (left) + live preview (right).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

Item {
    id: r
    readonly property var cur: win.results[win.sel] || null
    property var pv: ({})
    property int pvToken: -1
    property bool pvPending: false
    property string pvFor: ""
    // previews load off the UI thread (projects run git), debounced so hover sweeps stay smooth
    onCurChanged: {
        const want = cur && cur.preview ? JSON.stringify(cur) : ""
        if (want === pvFor && want !== "") return                 // same item re-delivered: keep what we have
        pvFor = want
        if (want === "") { pvTimer.stop(); pvPending = false; pv = ({}); return }
        pvPending = true; pvTimer.restart()
    }
    function reloadPv() { if (pvFor !== "") pvToken = search.previewAsync(pvFor) }
    Timer { id: pvTimer; interval: 45; onTriggered: r.reloadPv() }
    Connections {
        target: search
        function onPreviewReady() { r.reloadPv() }
        function onPreviewData(tok, json) { if (tok !== r.pvToken) return; r.pv = JSON.parse(json); r.pvPending = false }
        function onResults(g, json) { if (g > r.doneGen) r.doneGen = g; r.settled = false; settleT.restart() }
    }
    // "no matches" only once the newest query answered and slow sources had a moment — never "searching…" forever
    property int doneGen: -1
    property bool settled: false
    Connections { target: win; function onGenChanged() { r.settled = false; settleT.restart() } }
    Timer { id: settleT; interval: 900; onTriggered: r.settled = r.doneGen >= win.gen }

    // keep the scroll position when the same query re-delivers (fast → slow results); new query = top
    property int shownGen: -1
    property real lastHoverX: -1
    property real lastHoverY: -1
    function takeResults() {
        const same = win.gen === shownGen
        const y = list.contentY
        list.model = win.results
        if (same) list.contentY = Math.max(list.originY, Math.min(y, list.originY + list.contentHeight - list.height))
        shownGen = win.gen
    }
    Connections { target: win; function onResultsChanged() { r.takeResults() } }
    Component.onCompleted: takeResults()
    function hoverPick(ma, mx, my, i) {                         // only real pointer motion selects (not content moving under it)
        const p = ma.mapToItem(null, mx, my)
        if (Math.abs(p.x - lastHoverX) < 1 && Math.abs(p.y - lastHoverY) < 1) return
        lastHoverX = p.x; lastHoverY = p.y
        if (win.sel !== i) win.sel = i
    }

    function primaryLabel(it) {
        if (!it) return ""
        const t = it.action.type
        return ({app: it.kind === "setting" ? "Open setting" : "Launch", open: "Open", url: "Open in browser", copy: "Copy", power: it.title,
                 toggle: "Toggle", setToggle: "Apply", media: "Do it", volume: "Apply", brightness: "Apply", spawn: "Run", terminal: "Open",
                 view: "Go", clearclip: "Clear", capture: "Save", toggleTask: "Mark done / undone", note: "Open note", kill: "Stop process",
                 wifiConnect: "Connect", btConnect: it.action.on ? "Connect" : "Disconnect", shell: "Run", quit: "Quit",
                 ai_ask: "Ask", ai_do: "Plan actions", steps: "Run", win_focus: "Switch to window", browser: "Open", editor: "Open in editor",
                 docker: it.action.op === "stop" ? "Stop container" : "Start container", svc: "Status", audio_default: "Use this device",
                 schedule: "Schedule", unschedule: "Cancel it", screen: "Start", copy_image: "Copy image", fill: "Use", noop: "—",
                 weather: "Show forecast", pubip: "Find & copy", edit_file: "Edit", reload: "Re-scan",
                 ai_text: "Write it (local AI)", ai_copy: "Copy result", snippet: "Copy — paste with Ctrl+V", addSnippet: "Save snippet"})[t] || "Open"
    }

    RowLayout {
        anchors.fill: parent
        spacing: 14

        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 13
            ListView {
                id: list
                objectName: "resultList"
                anchors.fill: parent
                clip: true
                currentIndex: win.sel
                highlightMoveDuration: 0
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                ScrollBar.vertical: ThinBar {}
                section.property: "group"
                section.delegate: Item {
                    required property string section
                    width: ListView.view.width; height: 30
                    Text {
                        anchors { left: parent.left; leftMargin: 12; bottom: parent.bottom; bottomMargin: 6 }
                        text: section.toUpperCase()
                        color: c.muted; font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 2
                    }
                }
                delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool on: index === win.sel
                    width: list.width - (list.ScrollBar.vertical.visible ? 12 : 0); height: 50; radius: 11
                    color: rma.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.10) : on ? c.raised : "transparent"
                    Behavior on color { ColorAnimation { duration: 90 } }
                    Rectangle { anchors { left: parent.left; leftMargin: 2; verticalCenter: parent.verticalCenter }
                                width: 3; height: row.on ? 24 : 8; radius: 1.5; color: c.cyan; opacity: row.on ? 1 : 0
                                Behavior on height { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: 90 } } }
                    AppIcon {
                        id: ic
                        anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                        size: 28; name: row.modelData.icon
                    }
                    Column {
                        anchors { left: ic.right; leftMargin: 14; right: tag.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 3
                        Text { width: parent.width; text: row.modelData.title; color: row.on ? c.ice : c.soft; elide: Text.ElideRight; textFormat: Text.PlainText; maximumLineCount: 1
                               font.family: row.modelData.kind === "calc" ? c.mono : c.sans; font.pixelSize: row.modelData.kind === "calc" ? 17 : 14; font.weight: Font.Medium }
                        Text { width: parent.width; visible: text !== ""; text: row.modelData.sub; color: c.muted; elide: Text.ElideMiddle; textFormat: Text.PlainText
                               font.family: c.sans; font.pixelSize: 11 }
                    }
                    Text {
                        id: tag
                        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        visible: row.on
                        text: win.armedKey !== "" && win.armedKey.startsWith(row.modelData.key) ? "↵ again" : "↵"
                        color: win.armedKey !== "" ? c.red : c.cyan; font.family: c.mono; font.pixelSize: 12
                    }
                    MouseArea {
                        id: rma
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onPositionChanged: (m) => r.hoverPick(rma, m.x, m.y, row.index)
                        onClicked: (m) => { win.sel = row.index; win.runSel(m.button === Qt.RightButton) }
                    }
                }
                Empty { visible: list.count === 0 && win.outText === ""; text: r.settled ? "no matches\ntype  help  to see everything COBRA can do" : "searching…" }
            }
        }

        // ── preview ──
        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 9
            Item {
                anchors.fill: parent
                anchors.margins: 8

                // shell output
                Column {
                    anchors.fill: parent
                    visible: win.outText !== ""
                    spacing: 10
                    Text { width: parent.width; text: win.outTitle; color: c.cyan; font.family: c.mono; font.pixelSize: 13; elide: Text.ElideRight }
                    ScrollView {
                        width: parent.width; height: parent.height - 30
                        clip: true
                        ScrollBar.vertical: ThinBar {}
                        Component.onCompleted: { contentItem.boundsBehavior = Flickable.StopAtBounds; contentItem.flickDeceleration = 2600 }
                        TextArea {
                            readOnly: true; selectByMouse: true; background: null; wrapMode: TextArea.WrapAnywhere
                            text: win.outText; color: c.soft; font.family: c.mono; font.pixelSize: 12
                            selectionColor: c.cyan; selectedTextColor: "#03141a"
                        }
                    }
                }

                Column {
                    id: pvCol
                    anchors.fill: parent
                    visible: win.outText === "" && r.cur !== null
                    spacing: 14
                    Row {
                        spacing: 16
                        width: parent.width
                        AppIcon { size: 56; name: r.cur ? r.cur.icon : "" }
                        Column {
                            width: parent.width - 72; spacing: 5
                            anchors.verticalCenter: parent.verticalCenter
                            Text { width: parent.width; text: r.cur ? r.cur.title : ""; color: c.ice; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                                   textFormat: Text.PlainText
                                   font.family: r.cur && r.cur.kind === "calc" ? c.mono : c.sans; font.pixelSize: r.cur && r.cur.kind === "calc" ? 28 : 18; font.weight: Font.DemiBold }
                            Text { width: parent.width; text: r.cur ? r.cur.sub : ""; color: c.muted; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                                   textFormat: Text.PlainText; font.family: c.sans; font.pixelSize: 12 }
                        }
                    }
                    Rectangle { width: parent.width; height: 1; color: c.line }

                    // file facts
                    Column {
                        width: parent.width; spacing: 6
                        opacity: r.pvPending ? 0.45 : 1
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        visible: r.pv.path !== undefined
                        Repeater {
                            model: [["PATH", r.pv.path], ["SIZE", r.pv.size], ["MODIFIED", r.pv.modified], ["REMOTE", r.pv.remote]]
                            Row {
                                required property var modelData
                                visible: !!modelData[1]
                                spacing: 10
                                Text { width: 80; text: parent.modelData[0]; color: c.faint; font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 1.5 }
                                Text { width: pvCol.width - 90; text: parent.modelData[1] || ""; color: c.soft; font.family: c.mono; font.pixelSize: 12; wrapMode: Text.WrapAnywhere }
                            }
                        }
                    }
                    Rectangle {
                        visible: !!r.pv.color
                        width: parent.width; height: 120; radius: 14
                        color: r.pv.color || "transparent"
                        border.width: 1; border.color: c.line
                    }
                    Image {
                        visible: !!r.pv.image
                        source: r.pv.image || ""
                        width: parent.width; height: Math.min(parent.height * 0.55, 320)
                        fillMode: Image.PreserveAspectFit; asynchronous: true
                        sourceSize: Qt.size(800, 800)
                    }
                    Rectangle {
                        visible: !!r.pv.text
                        opacity: r.pvPending ? 0.45 : 1
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        width: parent.width
                        height: Math.min(pvText.implicitHeight + 24, pvCol.height - y - 70)
                        radius: 10; color: c.base; clip: true
                        Text { id: pvText; anchors { fill: parent; margins: 12 } text: r.pv.text || ""; color: c.soft; textFormat: Text.PlainText
                               wrapMode: Text.WrapAnywhere; font.family: c.mono; font.pixelSize: 11; lineHeight: 1.2; elide: Text.ElideRight }
                    }
                }

                // key hints
                Column {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    visible: win.outText === "" && r.cur !== null
                    spacing: 7
                    Repeater {
                        model: r.cur ? [["↵", r.primaryLabel(r.cur)]].concat(r.cur.alt ? [["⇧↵", r.cur.alt.label]] : []).concat(r.cur.ctrl ? [["⌃↵", r.cur.ctrl.label]] : []).concat(r.cur.complete ? [["⇥", "Complete path"]] : []).concat([["Ctrl C", "Copy " + (r.cur.action.path ? "path" : "text")]]) : []
                        Row {
                            required property var modelData
                            spacing: 10
                            Rectangle { width: kt.implicitWidth + 14; height: 22; radius: 6; color: c.raised; border.width: 1; border.color: c.line
                                        Text { id: kt; anchors.centerIn: parent; text: parent.parent.modelData[0]; color: c.cyan; font.family: c.mono; font.pixelSize: 11 } }
                            Text { text: parent.modelData[1]; color: c.muted; font.family: c.sans; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                }
            }
        }
    }
}
