// Settings: appearance · AI · startup & shortcuts · privacy · about. Backend: settings.py (cfg).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

Item {
    id: stv
    objectName: "settingsView"
    property bool active: false
    property var models: []
    property var ps: ({ok: true, gb: 0, models: []})
    property bool psLoaded: false
    property bool unloading: false
    property string autonomy: ai.autonomy()
    property int chatCount: 0
    property bool hasPin: false
    readonly property var about: JSON.parse(cfg.about)
    readonly property var accents: [["#22d3ee", "Cyan"], ["#a78bfa", "Violet"], ["#f472b6", "Pink"], ["#34d399", "Green"], ["#ffb547", "Amber"], ["#60a5fa", "Blue"]]
    readonly property var keeps: [["5m", "5 min"], ["30m", "30 min"], ["2h", "2 hours"]]
    readonly property var shortcuts: [["Meta+Space", "Open / hide COBRA"], ["Ctrl+1 … 7", "Switch views (6 = Work, 7 = Settings)"], ["Ctrl+K", "Search"],
                                      ["Ctrl+B", "Brain (in the AI tab)"], ["Ctrl+N", "New note"], ["Esc", "Hide"], ["Ctrl+Q", "Quit"]]

    function pretty(n) { return n === "" ? "same as smart model" : n.replace(":latest", "").replace("huihui_ai/", "").replace("-abliterated", " uncensored") }
    function refresh() {
        ai.modelsAsync(); cfg.psAsync()
        autonomy = ai.autonomy(); hasPin = ai.hasPin()
        chatCount = JSON.parse(ai.sessions()).length
    }
    onActiveChanged: if (active) refresh()

    Connections {
        target: ai
        function onModelsReady(json) { if (stv.active) stv.models = JSON.parse(json) }
        function onChanged() { if (stv.active) { stv.autonomy = ai.autonomy(); stv.chatCount = JSON.parse(ai.sessions()).length } }
    }
    Connections {
        target: cfg
        function onPsReady(json) { stv.ps = JSON.parse(json); stv.psLoaded = true; stv.unloading = false }
        function onToast(t) { win.say(t) }
    }

    // ── small local components ──
    component Label2: Column {                          // title + optional grey line under it
        property string title
        property string sub: ""
        spacing: 3
        Text { text: parent.title; color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium }
        Text { visible: text !== ""; text: parent.sub; color: c.muted; font.family: c.sans; font.pixelSize: 11
               width: parent.width; wrapMode: Text.WordWrap }
    }
    component Toggle: Rectangle {                       // on/off switch
        id: tg
        property bool on: false
        signal toggled()
        readonly property bool hot: tgMa_hh.hovered
        width: 42; height: 24; radius: 12
        color: on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], tgMa.pressed ? 0.42 : hot ? 0.34 : 0.26) : tgMa.pressed ? Qt.rgba(1, 1, 1, 0.14) : hot ? Qt.rgba(1, 1, 1, 0.09) : Qt.rgba(1, 1, 1, 0.05)
        border.width: 1; border.color: on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : hot ? Qt.rgba(1, 1, 1, 0.16) : c.line
        scale: tgMa.pressed ? 0.95 : 1
        Behavior on color { ColorAnimation { duration: 80 } }
        Behavior on border.color { ColorAnimation { duration: 80 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Rectangle {
            width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter
            x: tg.on ? parent.width - width - 4 : 4
            color: tg.on ? c.cyan : tg.hot ? c.soft : c.muted
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 80 } }
        }
        HoverHandler { id: tgMa_hh }
        MouseArea { id: tgMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tg.toggled() }
    }
    component Swatch: Rectangle {
        id: sw
        property color tint
        property string name
        property bool on: false
        signal picked()
        width: 34; height: 34; radius: 17
        color: "transparent"
        border.width: 2; border.color: on ? c.ice : swMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.25) : "transparent"
        Behavior on border.color { ColorAnimation { duration: 70 } }
        Rectangle {
            anchors.centerIn: parent; width: 24; height: 24; radius: 12; color: sw.tint
            scale: swMa.pressed ? 0.88 : swMa_hh.hovered ? 1.08 : 1
            Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
            Text { anchors.centerIn: parent; visible: sw.on; text: "✓"; color: "#03141a"; font.pixelSize: 12; font.bold: true }
        }
        HoverHandler { id: swMa_hh }
        MouseArea { id: swMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sw.picked() }
        ToolTip.visible: swMa_hh.hovered; ToolTip.delay: 500; ToolTip.text: name
    }
    component Picker: Btn {                             // current model ▾ → popup list of installed Ollama models
        id: pk
        property string value: ""
        property bool allowSame: false
        signal chose(string name)
        text: stv.pretty(value) + "   ▾"
        onClicked: pkPop.open()
        Connections { target: stv; function onActiveChanged() { if (!stv.active) pkPop.close() } }   // never left floating over another tab
        Popup {
            id: pkPop
            y: pk.height + 6; x: pk.width - width
            width: 300; padding: 6
            background: Rectangle { radius: 12; color: c.raised; border.width: 1; border.color: c.line }
            contentItem: Column {
                spacing: 2
                Text { visible: stv.models.length === 0; width: 288; padding: 10; wrapMode: Text.WordWrap
                       text: "No models found — is Ollama running?"; color: c.muted; font.family: c.sans; font.pixelSize: 12 }
                Repeater {
                    model: (pk.allowSame ? [{name: "", size: ""}] : []).concat(stv.models)
                    Rectangle {
                        required property var modelData
                        readonly property bool on: modelData.name === pk.value
                        width: 288; height: 36; radius: 9
                        color: pMa.pressed ? Qt.rgba(1, 1, 1, 0.1) : pMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                        Behavior on color { ColorAnimation { duration: 100 } }
                        Text { x: 12; width: 200; anchors.verticalCenter: parent.verticalCenter; text: stv.pretty(parent.modelData.name); elide: Text.ElideRight
                               color: parent.on ? c.cyan : pMa_hh.hovered ? c.ice : c.soft; font.family: c.sans; font.pixelSize: 13 }
                        Text { anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                               text: parent.on ? "✓" : parent.modelData.size; color: parent.on ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 10 }
                        HoverHandler { id: pMa_hh }
                        MouseArea { id: pMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { pk.chose(parent.modelData.name); pkPop.close() } }
                    }
                }
            }
        }
    }
    component Sep: Rectangle { Layout.fillWidth: true; Layout.topMargin: 2; Layout.bottomMargin: 2; height: 1; color: c.line; opacity: 0.6 }
    component PathRow: Item {                           // label · path (click copies)
        id: pr
        property string label
        property string path
        Layout.fillWidth: true; height: 30
        Rectangle { anchors.fill: parent; anchors.leftMargin: -6; anchors.rightMargin: -6; radius: 8
                    color: prMa.pressed ? Qt.rgba(1, 1, 1, 0.08) : prMa_hh.hovered ? c.raised : "transparent"
                    Behavior on color { ColorAnimation { duration: 100 } } }
        Text { id: prl; width: 92; anchors.verticalCenter: parent.verticalCenter; text: pr.label; color: c.muted
               font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2 }
        Text { anchors { left: prl.right; right: prc.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
               text: pr.path; color: prMa_hh.hovered ? c.ice : c.soft; elide: Text.ElideMiddle; font.family: c.mono; font.pixelSize: 11 }
        Text { id: prc; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
               text: "⧉"; color: c.cyan; opacity: prMa_hh.hovered ? 1 : 0; font.pixelSize: 12
               Behavior on opacity { NumberAnimation { duration: 100 } } }
        HoverHandler { id: prMa_hh }
        MouseArea { id: prMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { sys.copy(pr.path); win.say("⧉  copied " + pr.path) } }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: cols.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        ScrollBar.vertical: ThinBar {}

        RowLayout {
            id: cols
            width: flick.width - (flick.ScrollBar.vertical.visible ? 14 : 0)
            spacing: 14

            // ═════ left column ═════
            ColumnLayout {
                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
                spacing: 14

                Panel {                                                     // APPEARANCE
                    Layout.fillWidth: true; Layout.preferredHeight: apC.implicitHeight + 66
                    label: "APPEARANCE"; glyph: String.fromCodePoint(0xF03D8)
                    ColumnLayout {
                        id: apC
                        anchors { left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8 }
                        spacing: 12
                        Label2 { Layout.fillWidth: true; title: "Accent colour"
                                 sub: cfg.accent === cfg.accentRunning ? "Used for highlights, focus rings and active buttons." : "Saved — restart COBRA to see it everywhere." }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Repeater {
                                model: stv.accents
                                Swatch { required property var modelData
                                         tint: modelData[0]; name: modelData[1]; on: cfg.accent === modelData[0]
                                         onPicked: { cfg.setAccent(modelData[0]); win.say("accent → " + modelData[1].toLowerCase()) } }
                            }
                            Item { Layout.fillWidth: true }
                            Btn { visible: cfg.accent !== cfg.accentRunning; text: "Restart to apply"; glyph: "↻"; active: true
                                  onClicked: { organizer.flush(); win.say("restarting COBRA…"); ai.restartSoon() } }
                        }
                        Sep {}
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Reduce motion"; sub: "Stops the AI orb pulse and typing dots." }
                            Toggle { on: cfg.reduceMotion; onToggled: cfg.setReduceMotion(!cfg.reduceMotion) }
                        }
                    }
                }

                Panel {                                                     // AI
                    Layout.fillWidth: true; Layout.preferredHeight: aiC.implicitHeight + 66
                    label: "AI"; glyph: String.fromCodePoint(0xF09D1)
                    action: "↻"; actionTip: "Refresh models and memory use"
                    onActionClicked: stv.refresh()
                    ColumnLayout {
                        id: aiC
                        anchors { left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8 }
                        spacing: 12
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Smart model"; sub: "Tasks and tool use." }
                            Picker { value: cfg.chatModel; onChose: (n) => ai.setModel(n) }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Fast model"; sub: "Quick conversation replies." }
                            Picker { value: cfg.fastModel; allowSame: true; onChose: (n) => cfg.setFastModel(n) }
                        }
                        Sep {}
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Autonomy"
                                     sub: stv.autonomy === "full" ? "Runs everything without asking." : "Asks before rm, sudo, kill, shutdown…" }
                            Btn { text: "Ask before risky"; active: stv.autonomy !== "full"; onClicked: ai.setAutonomy("ask") }
                            Btn { text: "Full auto"; active: stv.autonomy === "full"; onClicked: ai.setAutonomy("full") }
                        }
                        Sep {}
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Speak her replies"
                                     sub: voice.installed ? "Reads every AI reply aloud (local voice). Dictation: " + (voice.hotkey || "Meta+H") + "." : (voice.installHint || "voice isn't set up") }
                            Toggle { on: voice.autospeak; enabled: voice.installed; onToggled: voice.setAutospeak(!voice.autospeak) }
                        }
                        ColumnLayout {                                          // her voice: ▶ to listen, click a name to choose
                            id: vpick
                            Layout.fillWidth: true; spacing: 4
                            visible: voice.installed
                            property var list: JSON.parse(voice.voices())
                            Connections { target: voice; function onChanged() { vpick.list = JSON.parse(voice.voices()) } }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Label2 { Layout.fillWidth: true; title: "Her voice"
                                         sub: voice.engineId === "kokoro" ? "Kokoro sounds human · ▶ listen, click to use"
                                                                         : "Piper is lighter, more robotic · ▶ listen, click to use" }
                                Btn { text: "Kokoro · natural"; active: voice.engineId === "kokoro"; onClicked: voice.setEngine("kokoro") }
                                Btn { text: "Piper · classic"; active: voice.engineId === "piper"; onClicked: voice.setEngine("piper") }
                            }
                            Text { Layout.fillWidth: true; visible: !voice.kokoroReady; wrapMode: Text.WrapAnywhere
                                   text: "kokoro isn't installed: " + voice.kokoroHint; color: c.muted; font.family: c.mono; font.pixelSize: 10 }
                            Flow {
                                Layout.fillWidth: true; spacing: 6
                                Repeater {
                                    model: vpick.list
                                    Rectangle {
                                        required property var modelData
                                        width: vrow.implicitWidth + 16; height: 30; radius: 15
                                        color: modelData.current ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.16)
                                             : vnm_hh.hovered ? c.raised : "transparent"
                                        border.width: 1; border.color: modelData.current ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : c.line
                                        Behavior on color { ColorAnimation { duration: 70 } }
                                        Row {
                                            id: vrow; anchors.centerIn: parent; spacing: 6
                                            Rectangle {
                                                width: 20; height: 20; radius: 10; anchors.verticalCenter: parent.verticalCenter
                                                color: vpl.pressed ? c.accentPress : vpl_hh.hovered ? c.accentHover : Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.22)
                                                scale: vpl.pressed ? 0.9 : 1
                                                Behavior on color { ColorAnimation { duration: 70 } }
                                                Text { anchors.centerIn: parent; anchors.horizontalCenterOffset: 1; text: "▶"; font.pixelSize: 9
                                                       color: vpl_hh.hovered ? "#03141a" : c.cyan }
                                                HoverHandler { id: vpl_hh }
                                                MouseArea { id: vpl; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor; onClicked: voice.preview(modelData.id) }
                                            }
                                            Text { text: (modelData.current ? "✓ " : "") + modelData.label; anchors.verticalCenter: parent.verticalCenter
                                                   color: modelData.current ? c.cyan : vnm_hh.hovered ? c.ice : c.soft; font.family: c.sans; font.pixelSize: 12
                                                   HoverHandler { id: vnm_hh }
                                                   MouseArea { id: vnm; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true
                                                               cursorShape: Qt.PointingHandCursor; onClicked: voice.setVoice(modelData.id) } }
                                        }
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true; Layout.topMargin: 6; spacing: 12
                                Label2 { Layout.fillWidth: true; title: "Human touches"
                                         sub: "Pauses, umm/hmm, sighs & laughs, delivery that fits the mood." }
                                Toggle { on: voice.human; onToggled: voice.setHuman(!voice.human) }
                            }
                            RowLayout {
                                Layout.fillWidth: true; Layout.topMargin: 4; spacing: 6
                                visible: voice.engineId === "kokoro"
                                Label2 { Layout.fillWidth: true; title: "Mood test"; sub: "the same voice, four moods" }
                                Repeater {
                                    model: [["work", "Work"], ["soft", "Soft"], ["playful", "Playful"], ["angry", "Angry"]]
                                    Btn { required property var modelData; text: "▶  " + modelData[1]; onClicked: voice.moodPreview(modelData[0]) }
                                }
                            }
                        }
                        Sep {}
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Keep models loaded"; sub: "Longer = faster replies, more RAM held." }
                            Repeater {
                                model: stv.keeps
                                Btn { required property var modelData
                                      text: modelData[1]; active: cfg.keepAlive === modelData[0]; onClicked: cfg.setKeepAlive(modelData[0]) }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Column {
                                Layout.fillWidth: true; spacing: 3
                                Row {
                                    spacing: 6
                                    Text { text: !stv.psLoaded ? "Checking memory…" : !stv.ps.ok ? "Ollama isn't running" : stv.ps.models.length === 0 ? "No AI model loaded" : "AI is using"
                                           color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium }
                                    Text { visible: stv.psLoaded && stv.ps.ok && stv.ps.models.length > 0; text: stv.ps.gb.toFixed(1) + " GB RAM"
                                           color: stv.ps.gb > 6 ? c.amber : c.cyan; font.family: c.mono; font.pixelSize: 13; font.bold: true }
                                }
                                Text { width: parent.width; elide: Text.ElideRight; color: c.muted; font.family: c.mono; font.pixelSize: 11
                                       text: stv.ps.models.length ? stv.ps.models.map(m => stv.pretty(m.name) + " " + m.gb + " GB").join("  ·  ") : "nothing held in memory" }
                            }
                            Btn { text: stv.unloading ? "Unloading…" : "Unload now"; glyph: "⏏"
                                  onClicked: { if (stv.unloading) return; stv.unloading = true; cfg.unloadAsync() } }
                        }
                    }
                }
            }

            // ═════ right column ═════
            ColumnLayout {
                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
                spacing: 14

                Panel {                                                     // STARTUP & SHORTCUTS
                    Layout.fillWidth: true; Layout.preferredHeight: suC.implicitHeight + 66
                    label: "STARTUP · SHORTCUTS"; glyph: String.fromCodePoint(0xF0463)
                    ColumnLayout {
                        id: suC
                        anchors { left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8 }
                        spacing: 10
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Start COBRA at login"; sub: "Runs hidden in the background, ready on Meta+Space." }
                            Toggle { on: cfg.autostart; onToggled: cfg.setAutostart(!cfg.autostart) }
                        }
                        Sep {}
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2; columnSpacing: 14; rowSpacing: 7
                            Repeater {
                                model: stv.shortcuts.length * 2
                                Item {
                                    required property int index
                                    readonly property var row: stv.shortcuts[Math.floor(index / 2)]
                                    Layout.fillWidth: index % 2 === 1
                                    implicitWidth: index % 2 === 0 ? 110 : kd.implicitWidth; implicitHeight: 22
                                    Rectangle { visible: parent.index % 2 === 0; height: 22; width: kt.implicitWidth + 16; radius: 6
                                                color: Qt.rgba(1, 1, 1, 0.04); border.width: 1; border.color: c.line
                                                Text { id: kt; anchors.centerIn: parent; text: parent.parent.row[0]; color: c.cyan; font.family: c.mono; font.pixelSize: 11 } }
                                    Text { id: kd; visible: parent.index % 2 === 1; anchors.verticalCenter: parent.verticalCenter
                                           text: parent.row[1]; color: c.soft; font.family: c.sans; font.pixelSize: 12 }
                                }
                            }
                        }
                    }
                }

                Panel {                                                     // BACKGROUND: everything COBRA does on its own
                    id: bgPanel
                    Layout.fillWidth: true; Layout.preferredHeight: bgC.implicitHeight + 66
                    label: "BACKGROUND ACTIVITY"; glyph: String.fromCodePoint(0xF0150)
                    property var tts: ({})
                    property int siteCount: 0
                    function reload() { tts = JSON.parse(tt.state()); siteCount = (JSON.parse(sites.list ? sites.list() : "[]") || []).length }
                    Connections { target: stv; function onActiveChanged() { if (stv.active) bgPanel.reload() } }
                    Component.onCompleted: reload()
                    ColumnLayout {
                        id: bgC
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                        spacing: 10
                        Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: c.muted; font.family: c.sans; font.pixelSize: 11
                               text: "While hidden, COBRA only does what's switched on here. Everything else runs only when you open its tab." }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Time tracking"
                                     sub: "Notes which app/project is active (window changes only, ~0% CPU). Paused when idle or locked." }
                            Toggle { on: !!bgPanel.tts.enabled; onToggled: { tt.setEnabled(!bgPanel.tts.enabled); bgPanel.reload() } }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Update checks"
                                     sub: "Looks for Arch/AUR updates every 6 h at idle priority (never in the first 20 min after login)." }
                            Toggle { on: cfg.bgUpdates; onToggled: cfg.setBgUpdates(!cfg.bgUpdates) }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Daily backup"
                                     sub: "One encrypted backup a day at idle priority (never in the first 20 min after login). Folder and restore: Privacy." }
                            Toggle { on: cfg.privacy.daily; onToggled: cfg.privacy.setDaily(!cfg.privacy.daily) }
                        }
                        Label2 { Layout.fillWidth: true; title: "Site monitor"
                                 sub: bgPanel.siteCount > 0 ? "Checks your " + bgPanel.siteCount + " site(s) every 10 min — remove sites in WORK to stop it."
                                                            : "Off — it only runs once you add a site in WORK." }
                        Label2 { Layout.fillWidth: true; title: "AI models"
                                 sub: "Load only when you use the AI or a writing tool, and unload after the time set above. Never at login." }
                        Label2 { Layout.fillWidth: true; title: "Voice"
                                 sub: "Starts when you press Meta+H or the mic, quits after 15 min unused." }
                    }
                }

                Panel {                                                     // PRIVACY
                    Layout.fillWidth: true; Layout.preferredHeight: prvC.implicitHeight + 66
                    label: "PRIVACY"; glyph: String.fromCodePoint(0xF099D)
                    ColumnLayout {
                        id: prvC
                        anchors { left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8 }
                        spacing: 12
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Clipboard history"; sub: "Everything Klipper remembers you copied." }
                            Btn { text: "Clear"; glyph: "⧉"; danger: true; confirm: true
                                  onClicked: { sys.clearClipboardAsync(); win.say("clipboard history cleared") } }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "AI chats"
                                     sub: stv.chatCount === 0 ? "No saved chats." : stv.chatCount + " saved chat" + (stv.chatCount === 1 ? "" : "s") + " on this laptop. Brain & memories are kept." }
                            Btn { text: "Delete all"; glyph: "✕"; danger: true; confirm: true; opacity: stv.chatCount ? 1 : 0.45
                                  onClicked: if (stv.chatCount) ai.clearSessions() }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Label2 { Layout.fillWidth: true; title: "Brain lock"
                                     sub: stv.hasPin ? "PIN set — the Brain locks itself whenever you leave the AI tab." : "No PIN yet — press Ctrl+B in the AI tab to set one." }
                            Chip { text: stv.hasPin ? "LOCKED" : "NO PIN"; tint: stv.hasPin ? c.green : c.amber }
                        }
                        PrivacyVault { Layout.fillWidth: true; active: stv.active }      // encryption · recovery code · backups
                    }
                }

                Panel {                                                     // ABOUT
                    Layout.fillWidth: true; Layout.preferredHeight: abC.implicitHeight + 66
                    label: "ABOUT"; glyph: String.fromCodePoint(0xF02FD)
                    ColumnLayout {
                        id: abC
                        anchors { left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8 }
                        spacing: 4
                        Row {
                            spacing: 10; bottomPadding: 6
                            Text { text: "◢"; color: c.cyan; font.family: c.mono; font.pixelSize: 15; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: "COBRA Command"; color: c.ice; font.family: c.sans; font.pixelSize: 15; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: stv.about.host; color: c.muted; font.family: c.mono; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                        }
                        PathRow { label: "APP"; path: stv.about.appDir }
                        PathRow { label: "AI DATA"; path: stv.about.dataDir }
                        PathRow { label: "CONFIG"; path: stv.about.config }
                        Sep {}
                        Text { Layout.fillWidth: true; text: stv.about.hardware; color: c.soft; elide: Text.ElideRight; font.family: c.mono; font.pixelSize: 11 }
                        Text { Layout.fillWidth: true; text: stv.about.system; color: c.muted; elide: Text.ElideRight; font.family: c.mono; font.pixelSize: 11 }
                    }
                }
            }
        }
    }
}
