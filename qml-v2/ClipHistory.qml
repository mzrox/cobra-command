// Clipboard › history (Klipper via sys.clipboardAsync). Search, ↑/↓ to select, Enter copies; hover: copy · ✨ writing tools.
// Refreshes every 2.5 s only while visible. Dev renders: HUD_SHOTS_START=fakeclip shows a built-in fake list (never real data).
import QtQuick
import QtQuick.Controls.Basic as C
import "WorkSync.js" as WS

Item {
    id: ch
    property bool active: false
    property string lastJson: ""
    property var all: []
    property int sel: 0
    readonly property int count: all.length
    readonly property bool fake: shots.devStart().startsWith("fakeclip")      // dev renders only: fakeclip | fakeclip0 (empty)
    property int menuRow: -1

    function kindOf(s) {
        const x = s.trim()
        if (/^https?:\/\/\S+$/i.test(x)) return "url"
        if (/^[\w.+-]+@[\w-]+\.[\w.-]+$/.test(x)) return "mail"
        if (/^(#[0-9a-f]{3,8}|rgba?\([^)]*\)|hsla?\([^)]*\)|oklch\([^)]*\))$/i.test(x)) return "color"
        if (/^(~|\/)[^\n]*$/.test(x) && x.indexOf(" ") < 0) return "path"
        if (/^[-+]?[\d.,\s]+$/.test(x) && /\d/.test(x)) return "number"
        const lines = x.split("\n").length
        if (/[{};]\s*$/m.test(x) || /^\s*(import|from|def|class|function|const|let|var|return|if|for|<\/?[a-z]+[\s>])/m.test(x) || /=>|\$\(|&&|\|\|/.test(x) && lines > 1) return "code"
        return "text"
    }
    readonly property var kindIcon: ({url: "link", mail: "mail", color: "palette", path: "folder", number: "hash", code: "code-xml", text: "type"})
    readonly property var kindName: ({url: "Link", mail: "Email", color: "Colour", path: "Path", number: "Number", code: "Code", text: "Text"})
    function describe(s, k) {
        const x = s.trim(), n = x.split("\n").length
        if (k === "url") { const m = x.match(/^https?:\/\/([^/?#]+)/i); return "Link · " + (m ? m[1] : "") }
        if (k === "code" || n > 1) return kindName[k] + " · " + n + " lines"
        return kindName[k] + " · " + x.length + (x.length === 1 ? " character" : " characters")
    }
    function rows(arr) {
        return arr.map(s => {
            const k = kindOf(s), first = (s.split("\n").find(l => l.trim() !== "") || s).replace(/\s+/g, " ").trim()
            return {clip: s, kind: k, first: first.slice(0, 300), desc: describe(s, k)}
        })
    }
    function load(arr) {
        all = arr
        apply()
    }
    function apply() {
        const q = filt.text.trim().toLowerCase()
        const arr = q ? all.filter(s => s.toLowerCase().indexOf(q) >= 0) : all
        if (lvHover.hovered && !q) WS.patch(clips, rows(arr), "clip"); else WS.sync(clips, rows(arr), "clip")
        if (sel >= clips.count) sel = Math.max(0, clips.count - 1)
    }
    function reload() {
        if (fake) { if (!all.length && shots.devStart() === "fakeclip") load(["https://github.com/acme/aurora-web/pull/42",
                                            "Thanks for the quick turnaround — can we move the review to Thursday at 3pm? I'll bring the updated mockups.",
                                            "#f7693b",
                                            "const total = items.reduce((sum, it) => sum + it.price * it.qty, 0);\nconsole.log(total);",
                                            "~/Projects/aurora-web/src/components/Hero.astro",
                                            "client@example.com",
                                            "4521.75",
                                            "Meeting notes\n- ship pricing table\n- fix mobile nav overflow\n- send invoice to Northwind"]); return }
        sys.clipboardAsync()
    }
    function move(d) { if (!clips.count) return; sel = Math.max(0, Math.min(clips.count - 1, sel + d)); lv.positionViewAtIndex(sel, ListView.Contain) }
    function copyAt(i) {
        if (i < 0 || i >= clips.count) return
        sys.copy(clips.get(i).clip); win.say("Copied"); reloadSoon.restart()
    }
    function clearAll() { sys.clearClipboardAsync(); win.say("Clipboard history cleared") }
    function focusSearch() { filt.focusInput() }

    Connections {
        target: sys
        enabled: !ch.fake
        function onClipboardReady(json) {
            if (json === ch.lastJson) return
            ch.lastJson = json
            ch.load(JSON.parse(json))
        }
    }
    onActiveChanged: { if (active) reload(); else aiMenu.close() }
    Component.onCompleted: reload()
    Timer { interval: 2500; running: ch.active && !ch.fake; repeat: true; onTriggered: ch.reload() }
    Timer { id: reloadSoon; interval: 400; onTriggered: ch.reload() }

    ListModel { id: clips }

    UiInput {
        id: filt
        x: 36; width: parent.width - 72
        icon: "search"; placeholder: "Search clipboard history"
        onTextChanged: { ch.sel = 0; ch.apply() }
        onAccepted: ch.copyAt(ch.sel)
        Keys.onUpPressed: ch.move(-1)
        Keys.onDownPressed: ch.move(1)
        Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && text !== "") e.accepted = true }
        Keys.onEscapePressed: (e) => { if (text !== "") text = ""; else e.accepted = false }
    }

    ListView {
        id: lv
        anchors { left: parent.left; right: parent.right; top: filt.bottom; bottom: parent.bottom; topMargin: 12; leftMargin: 36; rightMargin: 28 }
        clip: true; spacing: 2
        model: clips
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: false; cacheBuffer: 400
        C.ScrollBar.vertical: UiScrollBar {}
        HoverHandler { id: lvHover }
        Keys.onUpPressed: ch.move(-1)
        Keys.onDownPressed: ch.move(1)
        Keys.onReturnPressed: ch.copyAt(ch.sel)
        Keys.onEnterPressed: ch.copyAt(ch.sel)
        footer: Item { width: 1; height: 24 }

        delegate: UiRow {
            id: row
            required property int index
            required property string clip
            required property string kind
            required property string first
            required property string desc
            width: lv.width - 8
            selected: ch.sel === index
            mono: kind === "code" || kind === "path" || kind === "color" || kind === "number"
            title: first
            subtitle: desc
            meta: index === 0 && filt.text === "" ? "Latest" : ""
            alwaysShowActions: aiMenu.opened && ch.menuRow === index
            icon: kind === "color" ? "" : (ch.kindIcon[kind] || "type")
            lead: Rectangle {
                visible: row.kind === "color"
                anchors.centerIn: parent; width: 16; height: 16; radius: 4
                color: row.kind === "color" ? row.clip.trim() : "transparent"
                border.width: 1; border.color: t.lineStrong
            }
            onClicked: { ch.sel = index; lv.forceActiveFocus() }
            onDoubleClicked: ch.copyAt(index)
            UiIconButton { icon: "copy"; tip: "Copy"; box: 28; iconSize: 15; onClicked: { ch.sel = row.index; ch.copyAt(row.index) } }
            UiIconButton { id: spark; icon: "sparkles"; tip: "Writing tools (local AI)"; box: 28; iconSize: 15
                           active: aiMenu.opened && ch.menuRow === row.index
                           onClicked: { ch.sel = row.index; ch.menuRow = row.index; aiMenu.text = row.clip; aiMenu.openAt(spark) } }
        }
    }

    UiEmpty {
        visible: clips.count === 0
        anchors { horizontalCenter: lv.horizontalCenter; top: lv.top; topMargin: 70 }
        icon: filt.text.trim() !== "" ? "search" : "clipboard"
        text: filt.text.trim() !== "" ? "Nothing in history matches “" + filt.text.trim() + "”" : "Clipboard history is empty"
        hint: filt.text.trim() !== "" ? "Search looks through the full text of every entry."
                                        : "Copy something and it shows up here. Press Enter on an entry to copy it back, or use the sparkles button to fix, shorten or translate it with the local model."
        actionText: filt.text.trim() !== "" ? "Clear search" : ""
        onAction: filt.text = ""
    }

    // ✨ writing tools: the same local writing ops as `fix …` in the palette; the result streams into the palette
    UiMenu {
        id: aiMenu
        property string text: ""
        width: 230
        items: [{text: "Fix spelling & grammar", icon: "spell-check", action: "fix"},
                {text: "Rewrite clearly", icon: "wand-sparkles", action: "rewrite"},
                {text: "Make shorter", icon: "minimize-2", action: "short"},
                {text: "Summarize", icon: "list", action: "sum"},
                {text: "Translate", icon: "languages", action: "translate"},
                {text: "Draft a reply", icon: "message-square-reply", action: "reply"},
                {text: "Explain", icon: "lightbulb", action: "explain"}]
        onTriggered: (k) => { search.aiText(k, aiMenu.text) }
        onClosed: ch.menuRow = -1
    }
}
