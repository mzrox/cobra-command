// Settings → Assistant: smart / fast model, autonomy, keep-alive, AI memory instrument with unload.
import QtQuick

Column {
    id: as
    property bool active: false
    property var models: []
    property var ps: ({ok: true, gb: 0, models: []})
    property bool psLoaded: false
    property bool unloading: false
    property string autonomy: ai.autonomy()
    property string head: ai.headModel()
    property bool showBrowser: ai.browserVisible()
    readonly property var heads: JSON.parse(ai.headChoices())
    readonly property real ramGb: {
        const m = String(win.stats.memTotal || "").match(/([\d.]+)\s*([KMGT]?)/i)
        if (!m) return 0
        const v = parseFloat(m[1]), u = m[2].toUpperCase()
        return u === "T" ? v * 1024 : u === "M" ? v / 1024 : u === "K" ? v / 1048576 : v
    }
    function pretty(n) { return n.replace(":latest", "").replace("huihui_ai/", "").replace("-abliterated", " uncensored") }
    function refresh() { ai.modelsAsync(); cfg.psAsync(); autonomy = ai.autonomy() }
    onActiveChanged: if (active) refresh()
    spacing: 0

    Connections {
        target: ai
        function onModelsReady(json) { if (as.active) as.models = JSON.parse(json) }
        function onChanged() { if (as.active) as.autonomy = ai.autonomy() }
    }
    Connections {
        target: cfg
        function onPsReady(json) { as.ps = JSON.parse(json); as.psLoaded = true; as.unloading = false }
    }

    SettingsHead {
        title: "Assistant"; icon: "sparkles"; desc: "The models behind the assistant and how much it may do on its own."
        UiIconButton { icon: "refresh-cw"; tip: "Refresh models and memory use"; onClicked: as.refresh() }
    }
    SettingsRow {
        title: "Smart model"; desc: "Longer answers, and tasks unless a head is picked below."
        SettingsPicker { value: cfg.chatModel; models: as.models; pageActive: as.active; onChose: (n) => ai.setModel(n) }
    }
    SettingsRow {
        title: "Fast model"; desc: "Quick conversational replies."
        SettingsPicker { value: cfg.fastModel; models: as.models; allowSame: true; pageActive: as.active; onChose: (n) => cfg.setFastModel(n) }
    }
    SettingsRow {
        title: "Head model"
        desc: as.head.startsWith("claude:") ? "Plans and runs tasks. Cloud: the task and what she reads are sent to Claude."
                                            : "Plans and runs tasks step by step. Local and free."
        SettingsPicker { value: as.head; models: as.heads.concat(as.models); allowSame: true; pageActive: as.active
                         onChose: (n) => { ai.setHead(n); as.head = n } }
    }
    SettingsRow {
        title: "Browser"; desc: "Her own browser for websites and forms (never your Chrome)."
        UiSegmented { model: [["off", "Hidden"], ["on", "Visible"]]; current: as.showBrowser ? "on" : "off"
                      onPicked: (k) => { ai.setBrowserVisible(k === "on"); as.showBrowser = k === "on" } }
    }
    SettingsRow {
        title: "Autonomy"
        desc: as.autonomy === "full" ? "Runs every command without asking." : "Asks before rm, sudo, kill, shutdown and other risky commands."
        UiSegmented { model: [["ask", "Ask before risky"], ["full", "Full auto"]]; current: as.autonomy === "full" ? "full" : "ask"
                      onPicked: (k) => { ai.setAutonomy(k); as.autonomy = k } }
    }
    SettingsRow {
        title: "Keep models loaded"; desc: "Longer means faster replies, but the memory stays held."
        UiSegmented { model: [["5m", "5 min"], ["30m", "30 min"], ["2h", "2 hours"]]; current: cfg.keepAlive; onPicked: (k) => cfg.setKeepAlive(k) }
    }

    // memory instrument
    Item { width: 1; height: 8 }
    Rectangle {
        id: memPanel
        width: parent.width; height: 96; radius: t.r3
        color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
        readonly property bool held: as.psLoaded && as.ps.ok && as.ps.models.length > 0
        UiBrackets { inset: 5; len: 8; tone: memPanel.held ? Qt.alpha(t.accent, .55) : Qt.alpha(t.ink, .18) }
        Column {
            anchors { left: parent.left; leftMargin: 18; right: unload.left; rightMargin: 20; verticalCenter: parent.verticalCenter }
            spacing: 6
            Row {
                spacing: 8
                Item { width: 8; height: 8; anchors.verticalCenter: parent.verticalCenter; visible: memPanel.held
                       Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: Qt.alpha(t.accent, .22) }
                       Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: t.accent } }
                Text { text: !as.psLoaded ? "Checking memory…" : !as.ps.ok ? "Ollama isn't running" : as.ps.models.length === 0 ? "No model in memory" : "AI memory"
                       color: t.ink2; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                Text { visible: memPanel.held; text: as.ps.gb.toFixed(1); color: t.ink; font.family: t.mono; font.pixelSize: 20
                       font.weight: Font.Medium; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                Text { visible: memPanel.held; text: as.ramGb > 0 ? "GB of " + as.ramGb.toFixed(0) + " GB" : "GB"; color: t.ink3
                       font.family: t.mono; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            }
            UiSegMeter { width: parent.width; cells: 32; cellH: 6
                         pct: as.ramGb > 0 ? as.ps.gb / as.ramGb * 100 : 0
                         tone: as.ps.gb > 6 ? t.warning : t.accent }
            Text { width: parent.width; elide: Text.ElideRight; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                   text: as.ps.models.length ? as.ps.models.map(m => as.pretty(m.name) + " " + m.gb + " GB").join("  ·  ")
                                             : "models load when you ask something and unload after the time above" }
        }
        UiButton {
            id: unload
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            text: as.unloading ? "Unloading…" : "Unload now"; icon: "power"; busy: as.unloading
            enabled: as.psLoaded && as.ps.ok && as.ps.models.length > 0
            onClicked: { as.unloading = true; cfg.unloadAsync() }
        }
    }
    Item { width: 1; height: 8 }
}
