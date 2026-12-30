// System — the instrument panel: Overview (live readouts + process grid) · Updates · Cleanup · Storage (+ Downloads tidy) · Startup.
// Sub-views load on first visit and only the visible one does any work. care.requestTab(name) switches the sub-view (launcher).
import QtQuick
import QtQuick.Layouts

Item {
    id: sp
    property bool active: false
    property string sub: "overview"
    property var visited: ({overview: true})
    property bool tidyFocus: false
    readonly property var keys: ["overview", "updates", "cleanup", "storage", "startup"]
    readonly property var s: win.stats || ({})

    function openTab(name) {
        if (name === "downloads") { sub = "storage"; tidyFocus = true }
        else if (keys.indexOf(name) >= 0) sub = name
        care.clearPendingTab()
    }
    function cycle(d) { sub = keys[(keys.indexOf(sub) + d + keys.length) % keys.length] }
    property var views: ({})                                   // key → loaded sub-view item (reassigned so bindings update)
    function item(k) { return views[k] || null }
    onSubChanged: { if (!visited[sub]) { const v = Object.assign({}, visited); v[sub] = true; visited = v } }
    Connections { target: care; function onTabRequested(name) { sp.openTab(name) } }
    Component.onCompleted: {
        if (care.pendingTab !== "") openTab(care.pendingTab)
        const a = Qt.application.arguments.find(x => x.startsWith("--system-sub="))     // dev renders: pick the sub-view
        if (a) openTab(a.slice(13))
    }
    Connections {
        target: win
        function onFocusRequested(v) { if (v === "system") Qt.callLater(() => { const it = sp.item(sp.sub); if (it && it.focusMain) it.focusMain() }) }
    }
    Shortcut { sequence: "Ctrl+Tab"; enabled: sp.active; onActivated: sp.cycle(1) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; enabled: sp.active; onActivated: sp.cycle(-1) }

    // ── header ──
    Item {
        id: header
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 36; rightMargin: 36; topMargin: 28 }
        height: 60
        Column {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            spacing: 6
            Text { text: "System"; color: t.ink; font.family: t.sans; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
            Row {
                spacing: 10
                Text { text: "Up " + (sp.s.uptime || "—"); color: t.ink3; font.pixelSize: t.fsBody; font.features: { "tnum": 1 } }
                Rectangle { width: 3; height: 3; radius: 1.5; color: t.ink4; anchors.verticalCenter: parent.verticalCenter }
                Text { text: (sp.s.cores || "—") + " threads"; color: t.ink3; font.pixelSize: t.fsBody; font.features: { "tnum": 1 } }
                Rectangle { width: 3; height: 3; radius: 1.5; color: t.ink4; anchors.verticalCenter: parent.verticalCenter }
                Text { text: care.updateCount > 0 ? care.updateCount + (care.updateCount === 1 ? " update waiting" : " updates waiting") : "Up to date as of the last check"
                       color: t.ink3; font.pixelSize: t.fsBody; font.features: { "tnum": 1 } }
            }
        }
        // page actions: whatever the current sub-view offers
        Row {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8
            readonly property var up: sp.item("updates")
            readonly property var cl: sp.item("cleanup")
            readonly property var su: sp.item("startup")
            UiButton { visible: sp.sub === "updates"; text: parent.up && parent.up.checking ? "Checking…" : "Check now"; icon: "refresh-cw"
                       busy: !!(parent.up && parent.up.checking) && sp.active; onClicked: care.checkUpdates(true) }
            UiButton { visible: sp.sub === "updates"; text: "Update all"; icon: "square-terminal"; variant: "primary"
                       enabled: care.updateCount > 0; onClicked: care.updateAll() }
            UiButton { visible: sp.sub === "cleanup"; text: parent.cl && parent.cl.scanning ? "Measuring…" : "Rescan"; icon: "refresh-cw"
                       busy: !!(parent.cl && parent.cl.scanning) && sp.active; onClicked: if (parent.cl) parent.cl.rescan() }
            UiButton { visible: sp.sub === "startup"; text: "Reload"; icon: "refresh-cw"; onClicked: care.startupAsync() }
            UiButton { visible: sp.sub === "storage"; text: "Open home"; icon: "folder-open"; variant: "ghost"; onClicked: care.openPath("~") }
        }
    }

    UiSegmented {
        id: segs
        anchors { left: parent.left; leftMargin: 36; top: header.bottom; topMargin: 16 }
        model: [["overview", "Overview", "activity"], ["updates", "Updates", "package", care.updateCount > 0 ? care.updateCount : 0],
                ["cleanup", "Cleanup", "brush-cleaning"], ["storage", "Storage", "hard-drive"], ["startup", "Startup", "rocket"]]
        current: sp.sub
        onPicked: (k) => sp.sub = k
    }
    Row {                                                      // keyboard hint, quiet
        anchors { right: parent.right; rightMargin: 36; verticalCenter: segs.verticalCenter }
        spacing: 6
        visible: sp.width > 880
        UiKbd { keys: "Ctrl Tab"; anchors.verticalCenter: parent.verticalCenter }
        Text { text: "next view"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
    }

    // ── sub-views ──
    Item {
        id: bodyArea
        anchors { left: parent.left; right: parent.right; top: segs.bottom; bottom: parent.bottom; leftMargin: 36; rightMargin: 36; topMargin: 20; bottomMargin: 24 }
        Repeater {
            id: loaders
            model: [["overview", "SystemOverview.qml"], ["updates", "SystemUpdates.qml"], ["cleanup", "SystemCleanup.qml"],
                    ["storage", "SystemStorage.qml"], ["startup", "SystemStartup.qml"]]
            Loader {
                required property var modelData
                readonly property bool current: sp.sub === modelData[0]
                anchors.fill: parent
                visible: current
                active: !!sp.visited[modelData[0]]
                source: modelData[1]
                onLoaded: {
                    const v = Object.assign({}, sp.views); v[modelData[0]] = item; sp.views = v
                    item.active = Qt.binding(() => current && sp.active)
                    if (modelData[0] === "storage") {
                        item.tidyFocus = Qt.binding(() => sp.tidyFocus)
                        item.tidySeen.connect(() => sp.tidyFocus = false)
                    }
                }
            }
        }
    }
}
