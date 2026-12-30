// Assistant reply body: markdown text (selectable) with fenced code blocks pulled out into mono insets with Copy (+ Run for shell).
import QtQuick

Column {
    id: md
    property string content: ""
    property var cmds: []                                  // commands the backend extracted (unlabeled ``` blocks count too)
    property bool streaming: false
    property string sid: ""
    property color ink: t.ink
    property bool dim: false                               // notes: quieter, smaller
    spacing: 10

    readonly property var shellLangs: ["bash", "sh", "shell", "zsh", "console"]
    function split(s) {
        const out = []
        let i = 0
        while (i < s.length) {
            const a = s.indexOf("```", i)
            if (a < 0) { out.push({code: false, text: s.slice(i)}); break }
            if (a > i) out.push({code: false, text: s.slice(i, a)})
            const nl = s.indexOf("\n", a + 3)
            if (nl < 0) { out.push({code: true, lang: s.slice(a + 3).trim(), text: "", open: true}); break }
            const lang = s.slice(a + 3, nl).trim().toLowerCase()
            const b = s.indexOf("```", nl + 1)
            if (b < 0) { out.push({code: true, lang: lang, text: s.slice(nl + 1), open: true}); break }
            out.push({code: true, lang: lang, text: s.slice(nl + 1, b).replace(/\n$/, ""), open: false})
            i = b + 3
            if (s[i] === "\n") i++
        }
        return out.filter(p => p.code || p.text.trim() !== "")
    }
    readonly property var parts: split(content || "")

    // ── tiny markdown → Qt rich text (gives us paragraph rhythm, calm links, inline code chips; one selectable block) ──
    function rgba(c0, a) { const c = Qt.alpha(c0, 1); return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")" }
    function esc(x) { return x.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function inline(x) {
        const codes = []
        x = esc(x).replace(/`([^`]+)`/g, (_, c) => { codes.push(c); return "\u0001" + (codes.length - 1) + "\u0001" })
        x = x.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, '<a href="$2">$1</a>')
        x = x.replace(/(^|\s)(https?:\/\/[^\s<]+[^\s<.,;:!?)])/g, '$1<a href="$2">$2</a>')
        x = x.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>").replace(/__([^_]+)__/g, "<b>$1</b>")
        x = x.replace(/(^|[^*\w])\*([^*\s][^*]*?)\*(?![\w*])/g, "$1<i>$2</i>")
        x = x.replace(/(^|[^\w])_([^_\s][^_]*?)_(?!\w)/g, "$1<i>$2</i>")
        x = x.replace(/~~([^~]+)~~/g, "<s>$1</s>")
        x = x.replace(/<a href/g, '<a style="color:' + md.linkCol + ';text-decoration:underline" href')
        return x.replace(/\u0001(\d+)\u0001/g, (_, i) => '<span style="font-family:\'' + t.mono + '\';font-size:' + (md.fs - 1) + 'px;color:' + md.codeCol
                                                        + ';background-color:' + md.codeBg + '">&nbsp;' + codes[+i] + '&nbsp;</span>')
    }
    readonly property int fs: md.dim ? t.fsBody : t.fsHeading
    readonly property string linkCol: rgba(t.ink, 1)
    readonly property string codeCol: rgba(t.ink2, 1)
    readonly property string codeBg: rgba(t.ink, .08)
    function toHtml(src) {
        const out = []
        const lines = src.replace(/\r/g, "").split("\n")
        let para = [], lists = [], quote = []
        const gap = () => out.length ? 10 : 0
        function flushPara() { if (para.length) { out.push('<p style="margin-top:' + gap() + 'px;margin-bottom:0;line-height:135%">' + para.map(inline).join("<br>") + "</p>"); para = [] } }
        function flushQuote() { if (quote.length) { out.push('<p style="margin-top:' + gap() + 'px;margin-left:14px;color:' + rgba(t.ink3, 1) + ';line-height:135%">' + quote.map(inline).join("<br>") + "</p>"); quote = [] } }
        function closeLists(level) { while (lists.length > level) { const l = lists.pop(); out.push(l.type === "ol" ? "</ol>" : "</ul>") } }
        for (let i = 0; i < lines.length; i++) {
            const ln = lines[i]
            let mm
            if (ln.trim() === "") { flushPara(); flushQuote(); if (!(lines[i + 1] || "").match(/^\s*([-*+]|\d+[.)])\s+/)) closeLists(0); continue }
            if ((mm = ln.match(/^\s*(#{1,6})\s+(.*)$/))) {
                flushPara(); flushQuote(); closeLists(0)
                const sz = mm[1].length === 1 ? md.fs + 5 : mm[1].length === 2 ? md.fs + 3 : md.fs + 1
                out.push('<p style="margin-top:' + (out.length ? 18 : 0) + 'px;margin-bottom:0;font-size:' + sz + 'px;font-weight:600">' + inline(mm[2].replace(/\s#+\s*$/, "")) + "</p>")
                continue
            }
            if (ln.match(/^\s*([-*_])(\s*\1){2,}\s*$/)) { flushPara(); flushQuote(); closeLists(0); out.push('<hr style="margin-top:' + gap() + 'px"/>'); continue }
            if (ln.match(/^\s*\|.*\|\s*$/) && (lines[i + 1] || "").match(/^\s*\|?\s*:?-{2,}/)) {
                flushPara(); flushQuote(); closeLists(0)
                const cells = (r) => r.trim().replace(/^\||\|$/g, "").split("|").map(c => c.trim())
                const bc = rgba(t.ink, .12)
                let h = '<table cellspacing="0" cellpadding="6" style="margin-top:' + gap() + 'px;border-collapse:collapse;border-color:' + bc + ';border-style:solid;border-width:1px">'
                h += "<tr>" + cells(ln).map(c => '<td style="font-weight:600;border-color:' + bc + ';border-style:solid;border-width:1px">' + inline(c) + "</td>").join("") + "</tr>"
                i += 2
                while (i < lines.length && lines[i].match(/^\s*\|.*\|\s*$/)) {
                    h += "<tr>" + cells(lines[i]).map(c => '<td style="border-color:' + bc + ';border-style:solid;border-width:1px">' + inline(c) + "</td>").join("") + "</tr>"; i++
                }
                i--
                out.push(h + "</table>"); continue
            }
            if ((mm = ln.match(/^\s*>\s?(.*)$/))) { flushPara(); closeLists(0); quote.push(mm[1]); continue }
            if ((mm = ln.match(/^(\s*)([-*+]|\d+[.)])\s+(.*)$/))) {
                flushPara(); flushQuote()
                const level = Math.min(3, Math.floor(mm[1].replace(/\t/g, "    ").length / 2) + 1)
                const type = /\d/.test(mm[2]) ? "ol" : "ul"
                closeLists(level)
                if (lists.length === level && lists[level - 1].type !== type) closeLists(level - 1)
                while (lists.length < level) {
                    const first = lists.length === 0
                    out.push("<" + type + ' style="margin-top:' + (first ? gap() : 2) + 'px;margin-bottom:0;margin-left:0;-qt-list-indent:' + (lists.length + 1) + '"'
                             + (type === "ol" && first ? ' start="' + (parseInt(mm[2]) || 1) + '"' : "") + ">")
                    lists.push({type: type})
                }
                out.push('<li style="margin-top:4px;line-height:135%">' + inline(mm[3]) + "</li>")
                continue
            }
            if (lists.length && ln.match(/^\s{2,}\S/)) { out[out.length - 1] = out[out.length - 1].replace(/<\/li>$/, "<br>" + inline(ln.trim()) + "</li>"); continue }
            closeLists(0); flushQuote()
            para.push(ln)
        }
        flushPara(); flushQuote(); closeLists(0)
        return out.join("")
    }

    Repeater {
        model: md.parts
        Loader {
            required property var modelData
            width: md.width
            sourceComponent: modelData.code ? codeC : textC
            property var part: modelData
        }
    }

    Component {
        id: textC
        TextEdit {
            width: parent ? parent.width : 0
            text: parent ? md.toHtml(parent.part.text) : ""
            readOnly: true; selectByMouse: true
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.RichText
            color: md.ink
            font.family: t.sans; font.pixelSize: md.fs; font.italic: md.dim
            selectionColor: Qt.alpha(t.accent, .40); selectedTextColor: t.ink
            onLinkActivated: (l) => Qt.openUrlExternally(l)
            HoverHandler { enabled: parent.hoveredLink !== ""; cursorShape: Qt.PointingHandCursor }
        }
    }

    Component {
        id: codeC
        Rectangle {
            id: cb
            readonly property var p: parent ? parent.part : ({})
            readonly property string code: (p.text || "").trim()
            readonly property bool shell: md.shellLangs.indexOf(p.lang || "") >= 0
                                          || ((p.lang || "") === "" && (md.cmds || []).indexOf(code) >= 0)
            readonly property bool risky: /\b(rm|sudo|dd|mkfs|kill|pkill|killall|reboot|shutdown|poweroff|chmod|chown)\b/.test(code)
            width: parent ? parent.width : 0
            height: head.height + ct.contentHeight + 22
            radius: t.r3
            color: t.bg
            border.width: 1; border.color: t.line
            Item {
                id: head
                width: parent.width; height: 32
                Row {
                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    UiIcon { name: cb.shell ? "square-terminal" : "code"; size: 13; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: (cb.p.lang || (cb.shell ? "shell" : "code")) + (cb.p.open && md.streaming ? " · writing…" : "")
                           color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter }
                }
                Row {
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    spacing: 4
                    UiIconButton { icon: "copy"; tip: "Copy"; box: 24; iconSize: 13; onClicked: { sys.copy(cb.code); win.say("Copied") } }
                    UiButton {
                        visible: cb.shell && !md.streaming && md.sid !== ""
                        text: "Run"; icon: "play"; size: "sm"; variant: cb.risky ? "danger" : "secondary"
                        confirm: cb.risky; height: 24
                        onClicked: ai.runCmd(md.sid, cb.code)
                    }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: t.line }
            }
            TextEdit {
                id: ct
                anchors { left: parent.left; right: parent.right; top: head.bottom; margins: 12; topMargin: 10 }
                text: cb.code; readOnly: true; selectByMouse: true
                wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere; textFormat: TextEdit.PlainText
                color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall
                selectionColor: Qt.alpha(t.accent, .40); selectedTextColor: t.ink
            }
        }
    }
}
