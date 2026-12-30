// Work — the developer cockpit: Projects (git + dev servers) · Time (automatic tracking) · Workspaces · Sites (uptime board).
// Sub-views are created on first visit and kept; each one only loads/polls while it is the visible one.
import QtQuick
import QtQuick.Layouts

Item {
    id: page
    property bool active: false
    property string sub: "projects"
    property var visited: ({})
    onSubChanged: { const v = Object.assign({}, visited); v[sub] = true; visited = v }

    // header context: cheap reads of in-memory state, refreshed when the page shows
    property int nProj: 0
    property string today: ""
    property int sitesUp: 0
    property int sitesTotal: 0
    property int sitesDown: 0
    function summarize() {
        try { nProj = JSON.parse(proj.list()).length } catch (e) { nProj = 0 }
        try { today = JSON.parse(tt.state()).todayDur || "" } catch (e) { today = "" }
        try {
            const s = JSON.parse(sites.list())
            sitesTotal = s.length; sitesUp = s.filter(r => r.state === "up").length; sitesDown = s.filter(r => r.state === "down").length
        } catch (e) { sitesTotal = 0 }
    }
    onActiveChanged: if (active) summarize()
    Component.onCompleted: {
        summarize()
        for (const a of Qt.application.arguments) if (a.startsWith("--work-sub=")) sub = a.slice(11)    // dev renders only
        const v = {}; v[sub] = true; visited = Object.assign(v, visited)
    }
    Connections { target: sites; enabled: page.active; function onChanged() { page.summarize() } }
    Connections { target: proj; enabled: page.active; function onChanged() { page.nProj = JSON.parse(proj.list()).length } }

    Connections {
        target: win
        function onFocusRequested(v) { if (v === "work" && page.sub === "projects" && projL.item) projL.item.focusFilter(); }
    }

    readonly property string context: {
        const p = []
        if (nProj > 0) p.push(nProj === 1 ? "1 project" : nProj + " projects")
        if (today !== "") p.push(today + " tracked today")
        if (sitesTotal > 0) p.push(sitesDown > 0 ? sitesDown + " of " + sitesTotal + " sites down" : sitesUp + " of " + sitesTotal + " sites up")
        return p.join("  ·  ")
    }

    // ── header ──
    Item {
        id: head
        x: 36; y: 28
        width: page.width - 72; height: 58
        Column {
            anchors { left: parent.left; right: acts.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 6
            Text { text: "Work"; color: t.ink; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
            Text { width: parent.width; text: page.context; color: t.ink3; font.pixelSize: t.fsBody; elide: Text.ElideRight }
        }
        Row {
            id: acts
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8
            // projects
            UiButton { visible: page.sub === "projects"; text: "Refresh"; icon: "refresh-cw"; variant: "ghost"
                       busy: !!(projL.item && projL.item.busy) && page.active; onClicked: if (projL.item) projL.item.refresh() }
            // time
            Row {
                visible: page.sub === "time"; spacing: 8
                Text { text: timeL.item && timeL.item.tracking ? "Tracking" : "Paused"; color: t.ink3; font.pixelSize: t.fsBody
                       anchors.verticalCenter: parent.verticalCenter }
                UiToggle { on: !!(timeL.item && timeL.item.tracking); anchors.verticalCenter: parent.verticalCenter
                           onToggled: tt.setEnabled(!(timeL.item && timeL.item.tracking)) }
                Item { width: 4; height: 1 }
                UiButton { id: repB; text: "Report"; icon: "file-text"; onClicked: repMenu.openAt(repB) }
            }
            // workspaces
            UiButton { visible: page.sub === "workspaces" && !!wsL.item && !wsL.item.editing; text: "Save layout"; icon: "save"; variant: "ghost"
                       onClicked: wsL.item.startSave() }
            UiButton { visible: page.sub === "workspaces" && !!wsL.item && !wsL.item.editing; text: "New workspace"; icon: "plus"
                       onClicked: wsL.item.edit("") }
            // sites
            UiButton { visible: page.sub === "sites" && !!sitesL.item && sitesL.item.count > 0; text: "Check all"; icon: "refresh-cw"; variant: "ghost"
                       busy: !!(sitesL.item && sitesL.item.anyChecking) && page.active; onClicked: sites.checkNow("") }
            UiButton { visible: page.sub === "sites"; text: "Add site"; icon: "plus"; variant: "primary"
                       onClicked: if (sitesL.item) sitesL.item.openForm(null) }
        }
    }
    UiMenu {
        id: repMenu
        width: 250
        items: [{text: "This week's report", icon: "file-text", action: "0"}, {text: "Last week's report", icon: "history", action: "-1"}]
        onTriggered: (k) => { tt.weeklyReport(parseInt(k)); win.say("Writing the report…") }
    }

    UiSegmented {
        id: seg
        anchors { left: head.left; top: head.bottom; topMargin: 18 }
        model: [["projects", "Projects", "folder-git-2"], ["time", "Time", "timer"], ["workspaces", "Workspaces", "layout-grid"],
                ["sites", "Sites", "globe", page.sitesDown > 0 ? page.sitesDown : 0]]
        current: page.sub
        onPicked: (k) => page.sub = k
    }

    // ── sub-views ──
    Item {
        id: body
        anchors { left: parent.left; right: parent.right; top: seg.bottom; bottom: parent.bottom; topMargin: 20 }
        Loader {
            id: projL; anchors.fill: parent; visible: page.sub === "projects"; active: !!page.visited.projects
            source: "WorkProjects.qml"
            onLoaded: item.active = Qt.binding(() => page.active && page.sub === "projects")
        }
        Loader {
            id: timeL; anchors.fill: parent; visible: page.sub === "time"; active: !!page.visited.time
            source: "WorkTime.qml"
            onLoaded: item.active = Qt.binding(() => page.active && page.sub === "time")
        }
        Loader {
            id: wsL; anchors.fill: parent; visible: page.sub === "workspaces"; active: !!page.visited.workspaces
            source: "WorkSpaces.qml"
            onLoaded: item.active = Qt.binding(() => page.active && page.sub === "workspaces")
        }
        Loader {
            id: sitesL; anchors.fill: parent; visible: page.sub === "sites"; active: !!page.visited.sites
            source: "WorkSites.qml"
            onLoaded: item.active = Qt.binding(() => page.active && page.sub === "sites")
        }
    }
}
