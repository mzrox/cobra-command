// Settings → Privacy: encryption at rest (vault) · recovery code · encrypted backups. Backend: backup.py (cfg.privacy).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

ColumnLayout {
    id: pv
    property bool active: false
    property var st: ({})
    property bool loaded: false
    property bool confirmOff: false
    property string code: ""             // shown recovery code ("" = hidden)
    property bool codeIsNew: false
    property bool askPin: false
    property string pinFor: "show"       // show | regen
    property string codeErr: ""
    property var rinfo: null             // picked backup (info) or null
    property string rmsg: ""
    property bool rok: false
    readonly property var p: cfg.privacy
    readonly property var v: st.vault || ({})
    readonly property bool on: !!v.enabled && v.state === "ready"
    spacing: 12

    function refresh() { p.statusAsync() }
    function fmtTime(t) {
        if (!t) return "never"
        const d = (Date.now() / 1000 - t)
        if (d < 90) return "just now"
        if (d < 3600) return Math.round(d / 60) + " min ago"
        if (d < 86400) return Math.round(d / 3600) + " h ago"
        return new Date(t * 1000).toLocaleString(Qt.locale(), "ddd d MMM, HH:mm")
    }
    function size(n) { return n > 1048576 ? (n / 1048576).toFixed(1) + " MB" : Math.max(1, Math.round(n / 1024)) + " KB" }
    function askCode(kind) {
        codeErr = ""; pinFor = kind
        if (st.pinSet) { askPin = true; pinIn.text = ""; pinIn.forceActiveFocus() }
        else if (kind === "regen") p.regenerateCodeAsync("")
        else p.showCodeAsync("")
    }
    onActiveChanged: if (active) refresh(); else { code = ""; askPin = false; confirmOff = false }
    Component.onCompleted: refresh()

    Connections {
        target: pv.p
        function onStatusReady(j) { pv.st = JSON.parse(j); pv.loaded = true }
        function onCodeReady(j) {
            const r = JSON.parse(j)
            if (r.ok) { pv.code = r.code; pv.codeIsNew = !!r.new; pv.askPin = false; pv.codeErr = "" }
            else pv.codeErr = r.error
        }
        function onRestoreInfo(j) { const r = JSON.parse(j); if (r.error) win.say("!  " + r.error); else { pv.rinfo = r; pv.rmsg = ""; rcode.text = "" } }
        function onRestoreDone(j) { const r = JSON.parse(j); pv.rok = r.ok; pv.rmsg = r.msg; if (r.ok) pv.rinfo = null }
        function onBusyChanged() { if (!pv.p.busy) pv.refresh() }
    }

    // ── local components (same look as the rest of Settings) ──
    component Label2: Column {
        property string title
        property string sub: ""
        property color subColor: c.muted
        spacing: 3
        Text { text: parent.title; color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium }
        Text { visible: text !== ""; text: parent.sub; color: parent.subColor; font.family: c.sans; font.pixelSize: 11
               width: parent.width; wrapMode: Text.WordWrap }
    }
    component Toggle: Rectangle {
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
    component Field: TextField {
        implicitHeight: 32
        placeholderTextColor: c.faint; color: c.ice; font.family: c.mono; font.pixelSize: 12
        background: Rectangle { radius: 9; color: c.base; border.width: 1
                                border.color: parent.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : c.line
                                Behavior on border.color { ColorAnimation { duration: 70 } } }
    }
    component Sep: Rectangle { Layout.fillWidth: true; Layout.topMargin: 2; Layout.bottomMargin: 2; height: 1; color: c.line; opacity: 0.6 }

    Sep {}

    // ── encryption at rest ──
    RowLayout {
        Layout.fillWidth: true; spacing: 12
        Label2 {
            Layout.fillWidth: true; title: "Encryption at rest"
            sub: !pv.loaded ? "checking…"
               : pv.v.state === "locked" ? "Locked — the data key isn't available (KWallet reset or closed?). Files stay encrypted and untouched."
               : !pv.v.setup ? "Not set up yet — it switches on by itself the next time COBRA starts."
               : !pv.v.enabled ? "Off — chats, brain, journal, habits and snippets are stored as plain files."
               : pv.v.encrypted + " private file" + (pv.v.encrypted === 1 ? "" : "s") + " encrypted (AES-256)"
                 + (pv.v.plain ? ", " + pv.v.plain + " waiting" : "") + (pv.v.mode === "keyring" ? " · key in KWallet." : " · key in a file on this disk (weaker).")
        }
        Chip { visible: pv.loaded
               text: pv.v.state === "locked" ? "LOCKED" : !pv.v.enabled ? "OFF" : pv.v.mode === "keyfile" ? "KEY FILE" : "ENCRYPTED ✓"
               tint: pv.v.state === "locked" ? c.red : !pv.v.enabled || pv.v.mode === "keyfile" ? c.amber : c.green }
        Toggle { visible: pv.loaded && pv.v.state !== "locked"; on: !!pv.v.enabled && !pv.confirmOff
                 onToggled: { if (pv.p.busy) return; if (pv.v.enabled) pv.confirmOff = !pv.confirmOff; else pv.p.setVaultEnabled(true) } }
    }
    RowLayout {
        visible: pv.confirmOff
        Layout.fillWidth: true; spacing: 8
        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: c.amber; font.family: c.sans; font.pixelSize: 11
               text: "Turn encryption off? Every private file is decrypted back to plain text on this disk." }
        Btn { text: "Decrypt all"; danger: true; confirm: true; onClicked: { pv.confirmOff = false; pv.p.setVaultEnabled(false) } }
        Btn { text: "Cancel"; onClicked: pv.confirmOff = false }
    }
    RowLayout {
        visible: pv.loaded && pv.v.mode === "keyfile" && pv.v.state === "ready"
        Layout.fillWidth: true; spacing: 8
        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: c.muted; font.family: c.sans; font.pixelSize: 11
               text: "KWallet wasn't available at setup, so the key sits in ~/.local/share/cobra-ai/.vault-key." }
        Btn { text: "Move key to KWallet"; glyph: String.fromCodePoint(0xF0306); onClicked: pv.p.moveToKeyring() }
    }
    RowLayout {
        visible: pv.loaded && pv.v.state === "locked"
        Layout.fillWidth: true; spacing: 8
        Field { id: unlockIn; Layout.fillWidth: true; placeholderText: "recovery code  XXXX-XXXX-…"; onAccepted: pv.p.unlockWithCode(text) }
        Btn { text: "Unlock"; active: true; onClicked: pv.p.unlockWithCode(unlockIn.text) }
    }

    // ── recovery code ──
    RowLayout {
        visible: pv.loaded && !!pv.v.setup
        Layout.fillWidth: true; spacing: 12
        Label2 { Layout.fillWidth: true; title: "Recovery code"
                 subColor: pv.v.codeSaved ? c.muted : c.amber
                 sub: (pv.v.codeSaved ? "" : "Not saved yet. ") + "Needed to restore backups on a new machine, or if KWallet is reset." }
        Btn { visible: pv.code === "" && !pv.askPin; text: "Show"; glyph: String.fromCodePoint(0xF0208); active: !pv.v.codeSaved
              onClicked: pv.askCode("show") }
        Btn { visible: pv.code !== ""; text: "Hide"; onClicked: pv.code = "" }
    }
    RowLayout {
        visible: pv.askPin
        Layout.fillWidth: true; spacing: 8
        Field { id: pinIn; Layout.fillWidth: true; echoMode: TextInput.Password; placeholderText: "Brain PIN"
                onAccepted: pv.pinFor === "regen" ? pv.p.regenerateCodeAsync(text) : pv.p.showCodeAsync(text) }
        Btn { text: "OK"; active: true; onClicked: pv.pinFor === "regen" ? pv.p.regenerateCodeAsync(pinIn.text) : pv.p.showCodeAsync(pinIn.text) }
        Btn { text: "Cancel"; onClicked: { pv.askPin = false; pv.codeErr = "" } }
    }
    Text { visible: pv.codeErr !== ""; text: "!  " + pv.codeErr; color: c.red; font.family: c.sans; font.pixelSize: 11 }
    Rectangle {
        visible: pv.code !== ""
        Layout.fillWidth: true; implicitHeight: codeCol.implicitHeight + 24; radius: 12
        color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.07)
        border.width: 1; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35)
        ColumnLayout {
            id: codeCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 10
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: c.soft; font.family: c.sans; font.pixelSize: 11
                   text: (pv.codeIsNew ? "New code. Older backups still need the old one. " : "")
                         + "Write this down and keep it off this laptop. You need it to restore backups on a new machine or if KWallet is reset." }
            Text { Layout.alignment: Qt.AlignHCenter; text: pv.code; color: c.ice; font.family: c.mono; font.pixelSize: 17; font.bold: true
                   font.letterSpacing: 1.5 }
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Btn { text: "Copy"; glyph: "⧉"; onClicked: { sys.copy(pv.code); win.say("⧉  recovery code copied — paste it somewhere safe, then clear the clipboard") } }
                Btn { text: "I wrote it down"; glyph: "✓"; active: !pv.v.codeSaved; onClicked: { pv.p.codeSaved(); pv.code = "" } }
                Item { Layout.fillWidth: true }
                Btn { text: "New code"; glyph: "↻"; danger: true; confirm: true; onClicked: { pv.code = ""; pv.askCode("regen") } }
            }
        }
    }

    Sep {}

    // ── backups ──
    RowLayout {
        Layout.fillWidth: true; spacing: 12
        Label2 { Layout.fillWidth: true; title: "Daily encrypted backup"
                 subColor: pv.st.error ? c.amber : c.muted
                 sub: !pv.loaded ? "" : pv.st.error ? "Last try failed: " + pv.st.error
                    : "Last backup " + pv.fmtTime(pv.st.last) + (pv.st.last ? " · " + pv.st.lastSizeH + " · " + pv.st.lastFiles + " files" : "")
                      + (pv.st.count ? " · " + pv.st.count + " kept" : "") }
        Toggle { on: !!pv.st.daily; onToggled: pv.p.setDaily(!pv.st.daily) }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 12
        Column {
            Layout.fillWidth: true; spacing: 3
            Text { text: "Backup folder"; color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium }
            Text { width: parent.width; text: pv.st.destShort || ""; color: c.soft; elide: Text.ElideMiddle; font.family: c.mono; font.pixelSize: 11 }
            Text { visible: !!pv.st.sameDisk; width: parent.width; wrapMode: Text.WordWrap; color: c.amber; font.family: c.sans; font.pixelSize: 11
                   text: "Same disk as your data — pick a USB drive or a synced cloud folder (Google Drive / Dropbox / Nextcloud) for real protection." }
        }
        Btn { text: "Change…"; glyph: String.fromCodePoint(0xF024B); onClicked: pv.p.pickDestination() }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Label2 { Layout.fillWidth: true; title: "Keep"; sub: "Older backups are deleted." }
        Repeater {
            model: [7, 14, 30]
            Btn { required property int modelData
                  text: modelData + ""; active: pv.st.keep === modelData; onClicked: pv.p.setKeep(modelData) }
        }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Btn { text: pv.p.busy === "backing up" || pv.p.busy === "daily backup" ? "Backing up…" : "Back up now"; glyph: String.fromCodePoint(0xF0BE1); active: true
              opacity: pv.p.busy ? 0.6 : 1; onClicked: if (!pv.p.busy) pv.p.backupNow() }
        Btn { text: pv.p.busy === "restoring" ? "Restoring…" : "Restore…"; glyph: "↺"; opacity: pv.p.busy ? 0.6 : 1
              onClicked: if (!pv.p.busy) pv.p.pickRestore() }
        Item { Layout.fillWidth: true }
        Text { visible: pv.p.busy !== ""; text: pv.p.busy + "…"; color: c.muted; font.family: c.mono; font.pixelSize: 11 }
    }

    // ── restore: what's in the picked backup → code (if needed) → restore ──
    Rectangle {
        visible: pv.rinfo !== null
        Layout.fillWidth: true; implicitHeight: rCol.implicitHeight + 24; radius: 12
        color: c.raised; border.width: 1; border.color: c.line
        ColumnLayout {
            id: rCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 8
            Text { Layout.fillWidth: true; elide: Text.ElideMiddle; color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium
                   text: pv.rinfo ? "Backup from " + new Date(pv.rinfo.created * 1000).toLocaleString(Qt.locale(), "ddd d MMM yyyy, HH:mm") : "" }
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: c.muted; font.family: c.mono; font.pixelSize: 11
                   text: !pv.rinfo ? "" : (pv.rinfo.host + "  ·  " + (pv.rinfo.summary.files || 0) + " files  ·  " + pv.size(pv.rinfo.summary.bytes || 0)
                         + " (" + pv.size(pv.rinfo.size) + " packed)\n" + Object.keys(pv.rinfo.summary.roots || {}).map(k => k + " " + pv.size(pv.rinfo.summary.roots[k].bytes)).join("  ·  ")) }
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: c.soft; font.family: c.sans; font.pixelSize: 11
                   text: "Overwrites your current data with this backup. A safety backup of what's here now is made first. COBRA needs a restart afterwards." }
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Field { id: rcode; visible: !!(pv.rinfo && pv.rinfo.needsCode); Layout.fillWidth: true; placeholderText: "recovery code for this backup" }
                Item { visible: !rcode.visible; Layout.fillWidth: true }
                Btn { text: "Restore"; danger: true; confirm: true; onClicked: pv.p.restore(pv.rinfo.path, rcode.text) }
                Btn { text: "Cancel"; onClicked: pv.rinfo = null }
            }
        }
    }
    RowLayout {
        visible: pv.rmsg !== ""
        Layout.fillWidth: true; spacing: 8
        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: pv.rok ? c.green : c.red; font.family: c.sans; font.pixelSize: 12
               text: (pv.rok ? "✓  " : "!  ") + pv.rmsg }
        Btn { visible: pv.rok; text: "Restart COBRA"; glyph: "↻"; active: true; onClicked: { win.say("restarting COBRA…"); ai.restartSoon() } }
    }
}
