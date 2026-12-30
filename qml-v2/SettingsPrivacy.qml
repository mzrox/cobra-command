// Settings → Privacy & backup: vault instrument, encryption at rest, recovery code (PIN-gated), encrypted backups + restore,
// clipboard history, AI chats, Brain lock. Backend: backup.py (cfg.privacy), vault.py.
import QtQuick
import QtQuick.Controls.Basic as C

Column {
    id: pv
    property bool active: false
    property var st: ({})
    property bool loaded: false
    property bool confirmOff: false
    property string code: ""              // recovery code on screen ("" = hidden)
    property bool codeIsNew: false
    property bool askPin: false
    property string pinFor: "show"        // show | regen
    property string codeErr: ""
    property var rinfo: null              // the picked backup's info, or null
    property string rmsg: ""
    property bool rok: false
    property int chatCount: 0
    property bool hasPin: false
    readonly property var p: cfg.privacy
    readonly property var v: st.vault || ({})
    readonly property bool inlineOpen: askPin || code !== "" || confirmOff || rinfo !== null
    spacing: 0

    function refresh() {
        p.statusAsync(); hasPin = ai.hasPin()
        Qt.callLater(() => { pv.chatCount = JSON.parse(ai.sessions()).length })
    }
    function closeInline() { askPin = false; code = ""; confirmOff = false; rinfo = null; codeErr = "" }
    function fmtTime(ts) {
        if (!ts) return "never"
        const d = Date.now() / 1000 - ts
        if (d < 90) return "just now"
        if (d < 3600) return Math.round(d / 60) + " min ago"
        if (d < 86400) return Math.round(d / 3600) + " h ago"
        return new Date(ts * 1000).toLocaleString(Qt.locale(), "ddd d MMM, HH:mm")
    }
    function size(n) { return n > 1048576 ? (n / 1048576).toFixed(1) + " MB" : Math.max(1, Math.round(n / 1024)) + " KB" }
    function askCode(kind) {
        codeErr = ""; pinFor = kind
        if (st.pinSet) { askPin = true; pinIn.text = ""; Qt.callLater(() => pinIn.focusInput()) }
        else if (kind === "regen") p.regenerateCodeAsync("")
        else p.showCodeAsync("")
    }
    function submitPin() { if (pinFor === "regen") p.regenerateCodeAsync(pinIn.text); else p.showCodeAsync(pinIn.text) }
    onActiveChanged: if (active) refresh(); else { code = ""; askPin = false; confirmOff = false }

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
    Connections {
        target: ai
        function onChanged() { if (pv.active) Qt.callLater(() => { pv.chatCount = JSON.parse(ai.sessions()).length }) }
    }

    component Sub: Text { width: parent ? parent.width : 100; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall; lineHeight: 1.25 }
    component Inline: Item {                                       // inline panel opened by a row (code, PIN, confirm, restore)
        id: inl
        default property alias content: ic.data
        property color tone: t.ink
        property bool brackets: false
        width: parent.width; height: box.height + 16
        Rectangle {
            id: box
            width: parent.width; height: ic.implicitHeight + 32; radius: t.r3
            color: Qt.alpha(inl.tone, .045); border.width: 1; border.color: Qt.alpha(inl.tone, .16)
            UiBrackets { visible: inl.brackets; tone: Qt.alpha(t.accent, .6); inset: 4; len: 8 }
            Column { id: ic; x: 16; y: 16; width: parent.width - 32; spacing: 12 }
        }
    }
    component Gap: Item { width: 1; height: 12 }

    SettingsHead { title: "Privacy & backup"; icon: "shield-check"; desc: "Your private data is encrypted on this disk. Backups are encrypted too." }

    // ── vault instrument ──
    Rectangle {
        width: parent.width; height: 92; radius: t.r3
        color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
        readonly property bool ok: pv.loaded && pv.v.state === "ready" && !!pv.v.enabled
        UiBrackets { inset: 5; len: 8; tone: parent.ok ? Qt.alpha(t.accent, .55) : pv.v.state === "locked" ? Qt.alpha(t.danger, .7) : Qt.alpha(t.ink, .2) }
        Row {
            id: vrow
            anchors { left: parent.left; leftMargin: 18; right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
            spacing: 0
            readonly property real cw: width / 4
            Repeater {
                model: [
                    ["Encryption", !pv.loaded ? "…" : pv.v.state === "locked" ? "Locked" : !pv.v.enabled ? "Off" : "AES-256",
                     !pv.loaded ? "" : pv.v.mode === "keyring" ? "key in KWallet" : pv.v.mode === "keyfile" ? "key file on disk" : (pv.v.setup ? "" : "not set up")],
                    ["Encrypted files", pv.loaded && pv.v.enabled ? String(pv.v.encrypted || 0) : "—", pv.v.plain ? pv.v.plain + " waiting" : "private files"],
                    ["Last backup", pv.loaded ? pv.fmtTime(pv.st.last) : "…", pv.st.last ? (pv.st.lastSizeH || "") + " · " + (pv.st.lastFiles || 0) + " files" : ""],
                    ["Kept", pv.loaded ? String(pv.st.count || 0) : "—", "of " + (pv.st.keep || 14) + " max"]]
                Column {
                    required property var modelData
                    required property int index
                    width: vrow.cw; spacing: 4
                    Text { text: modelData[0]; color: t.ink3; font.pixelSize: t.fsSmall }
                    Text { text: modelData[1]; width: parent.width - 12; elide: Text.ElideRight; font.family: t.mono; font.pixelSize: 18; font.weight: Font.Medium
                           font.features: { "tnum": 1 }
                           color: index === 0 && pv.v.state === "locked" ? t.danger : index === 0 && pv.loaded && !pv.v.enabled ? t.warning : t.ink }
                    Text { text: modelData[2]; width: parent.width - 12; elide: Text.ElideRight; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                }
            }
        }
    }
    Gap {}

    // ── encryption at rest ──
    SettingsRow {
        title: "Encryption at rest"
        desc: !pv.loaded ? "Checking…"
            : pv.v.state === "locked" ? "Locked — the data key isn't available (KWallet reset or closed?). Files stay encrypted and untouched."
            : !pv.v.setup ? "Not set up yet — it switches on by itself the next time COBRA starts."
            : !pv.v.enabled ? "Off — chats, brain, journal, habits and snippets are stored as plain files."
            : "Chats, brain, journal, habits, snippets and documents are encrypted (AES-256)" + (pv.v.mode === "keyring" ? "; the key is in KWallet." : "; the key is in a file on this disk (weaker).")

        UiBadge { visible: pv.loaded; text: pv.v.state === "locked" ? "Locked" : !pv.v.enabled ? "Off" : pv.v.mode === "keyfile" ? "Key file" : "Encrypted"
                  icon: pv.v.state === "locked" ? "lock" : !pv.v.enabled ? "lock-open" : pv.v.mode === "keyfile" ? "triangle-alert" : "shield-check"
                  tone: pv.v.state === "locked" ? "danger" : !pv.v.enabled || pv.v.mode === "keyfile" ? "warning" : "success"
                  anchors.verticalCenter: parent.verticalCenter }
        UiToggle { visible: pv.loaded && pv.v.state !== "locked"; on: !!pv.v.enabled && !pv.confirmOff; anchors.verticalCenter: parent.verticalCenter
                   onToggled: { if (pv.p.busy) return; if (pv.v.enabled) pv.confirmOff = !pv.confirmOff; else pv.p.setVaultEnabled(true) } }
    }
    Inline {
        visible: pv.confirmOff; tone: t.warning
        Sub { text: "Turn encryption off? Every private file is decrypted back to plain text on this disk."; color: t.ink2 }
        Row { spacing: 8
              UiButton { text: "Decrypt everything"; icon: "lock-open"; variant: "danger"; confirm: true; size: "sm"; onClicked: { pv.confirmOff = false; pv.p.setVaultEnabled(false) } }
              UiButton { text: "Keep encrypted"; variant: "ghost"; size: "sm"; onClicked: pv.confirmOff = false } }
    }
    Inline {
        visible: pv.loaded && pv.v.mode === "keyfile" && pv.v.state === "ready"; tone: t.warning
        Sub { text: "KWallet wasn't available at setup, so the key sits in a file next to your data. Move it into KWallet for real protection." }
        UiButton { text: "Move key to KWallet"; icon: "key-round"; size: "sm"; onClicked: pv.p.moveToKeyring() }
    }
    Inline {
        visible: pv.loaded && pv.v.state === "locked"; tone: t.danger
        Sub { text: "Unlock with your recovery code to read your data again."; color: t.ink2 }
        Row { width: parent.width; spacing: 8
              UiInput { id: unlockIn; width: parent.width - 96; placeholder: "Recovery code  XXXX-XXXX-…"; input.font.family: t.mono; onAccepted: pv.p.unlockWithCode(text) }
              UiButton { text: "Unlock"; variant: "primary"; width: 88; onClicked: pv.p.unlockWithCode(unlockIn.text) } }
    }

    // ── recovery code ──
    SettingsRow {
        visible: pv.loaded && !!pv.v.setup
        title: "Recovery code"
        desc: "Needed to restore backups on a new machine, or if KWallet is reset." + (pv.st.pinSet ? " Asks for your Brain PIN." : "")
        note: pv.v.codeSaved ? "" : "Not written down yet"
        UiButton { visible: pv.code === "" && !pv.askPin; text: "Show"; icon: "eye"; variant: pv.v.codeSaved ? "secondary" : "primary"; onClicked: pv.askCode("show") }
        UiButton { visible: pv.code !== "" || pv.askPin; text: "Hide"; icon: "eye-off"; variant: "ghost"; onClicked: { pv.code = ""; pv.askPin = false; pv.codeErr = "" } }
    }
    Inline {
        visible: pv.askPin
        Sub { text: pv.pinFor === "regen" ? "Enter your Brain PIN to make a new recovery code." : "Enter your Brain PIN to show the recovery code."; color: t.ink2 }
        Row { width: parent.width; spacing: 8
              Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }
              Keys.onEscapePressed: { pv.askPin = false; pv.codeErr = "" }
              UiInput { id: pinIn; width: Math.min(260, parent.width - 180); placeholder: "Brain PIN"; icon: "lock-keyhole"; clearable: false
                        input.echoMode: TextInput.Password; input.passwordCharacter: "•"; input.font.family: t.mono
                        onAccepted: pv.submitPin() }
              UiButton { text: "Continue"; variant: "primary"; onClicked: pv.submitPin() }
              UiButton { text: "Cancel"; variant: "ghost"; onClicked: { pv.askPin = false; pv.codeErr = "" } } }
        Row { visible: pv.codeErr !== ""; spacing: 6
              UiIcon { name: "circle-alert"; size: 14; color: t.danger; anchors.verticalCenter: parent.verticalCenter }
              Text { text: pv.codeErr; color: t.danger; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter } }
    }
    Inline {
        visible: pv.code !== ""; tone: t.accent; brackets: true
        Sub { color: t.ink2
              text: (pv.codeIsNew ? "New code — older backups still need the old one. " : "")
                    + "Write this down and keep it off this laptop. You need it to restore backups on a new machine or if KWallet is reset." }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: pv.code; color: t.ink; font.family: t.mono; font.pixelSize: 20
               font.weight: Font.Medium; font.letterSpacing: 1.5; topPadding: 4; bottomPadding: 4 }
        Item {
            width: parent.width; height: 32
            Row { spacing: 8
                  UiButton { text: "Copy"; icon: "copy"; size: "sm"; onClicked: { sys.copy(pv.code); win.say("Recovery code copied — paste it somewhere safe, then clear the clipboard") } }
                  UiButton { text: "I wrote it down"; icon: "check"; size: "sm"; variant: pv.v.codeSaved ? "secondary" : "primary"; onClicked: { pv.p.codeSaved(); pv.code = "" } } }
            UiButton { anchors.right: parent.right; text: "New code"; icon: "rotate-cw"; size: "sm"; variant: "danger"; confirm: true
                       onClicked: { pv.code = ""; pv.askCode("regen") } }
        }
    }

    // ── backups ──
    SettingsRow {
        title: "Daily encrypted backup"
        desc: !pv.loaded ? "" : "Last backup " + pv.fmtTime(pv.st.last) + (pv.st.last ? " · " + pv.st.lastSizeH + " · " + pv.st.lastFiles + " files" : "") + (pv.st.count ? " · " + pv.st.count + " kept" : "")
        note: pv.st.error ? "Last try failed: " + pv.st.error : ""
        UiToggle { on: !!pv.st.daily; onToggled: pv.p.setDaily(!pv.st.daily) }
    }
    SettingsRow {
        title: "Backup folder"
        desc: pv.st.destShort || ""
        note: pv.st.sameDisk ? "Same disk as your data — pick a USB drive or a synced cloud folder for real protection." : ""
        UiButton { text: "Change…"; icon: "folder-open"; onClicked: pv.p.pickDestination() }
    }
    SettingsRow {
        title: "Keep"; desc: "Older backups are deleted."
        UiSegmented { model: [["7", "7"], ["14", "14"], ["30", "30"]]; current: String(pv.st.keep || 14); onPicked: (k) => pv.p.setKeep(parseInt(k)) }
    }
    SettingsRow {
        title: "Back up or restore"
        desc: pv.p.busy !== "" ? pv.p.busy.charAt(0).toUpperCase() + pv.p.busy.slice(1) + "…" : "Restoring makes a safety backup of what's here first."
        UiButton { text: "Back up now"; icon: "hard-drive"; variant: "primary"; busy: pv.p.busy === "backing up" || pv.p.busy === "daily backup"
                   enabled: pv.p.busy === "" || busy; onClicked: if (!pv.p.busy) pv.p.backupNow() }
        UiButton { text: "Restore…"; icon: "history"; busy: pv.p.busy === "restoring"; enabled: pv.p.busy === "" || busy
                   onClicked: if (!pv.p.busy) pv.p.pickRestore() }
    }
    Inline {
        visible: pv.rinfo !== null
        Text { width: parent.width; elide: Text.ElideMiddle; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium
               text: pv.rinfo ? "Backup from " + new Date(pv.rinfo.created * 1000).toLocaleString(Qt.locale(), "ddd d MMM yyyy, HH:mm") : "" }
        Text { width: parent.width; wrapMode: Text.Wrap; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; lineHeight: 1.3
               text: !pv.rinfo ? "" : (pv.rinfo.host + "  ·  " + ((pv.rinfo.summary || {}).files || 0) + " files  ·  " + pv.size((pv.rinfo.summary || {}).bytes || 0)
                     + " (" + pv.size(pv.rinfo.size || 0) + " packed)\n" + Object.keys((pv.rinfo.summary || {}).roots || {}).map(k => k + " " + pv.size(pv.rinfo.summary.roots[k].bytes)).join("  ·  ")) }
        Sub { color: t.ink2; text: "Overwrites your current data with this backup. A safety backup of what's here now is made first. COBRA needs a restart afterwards." }
        Row { width: parent.width; spacing: 8
              UiInput { id: rcode; visible: !!(pv.rinfo && pv.rinfo.needsCode); width: parent.width - 200; placeholder: "Recovery code for this backup"; input.font.family: t.mono }
              Item { visible: !rcode.visible; width: parent.width - 200; height: 1 }
              UiButton { text: "Restore"; variant: "danger"; confirm: true; onClicked: pv.p.restore(pv.rinfo.path, rcode.text) }
              UiButton { text: "Cancel"; variant: "ghost"; onClicked: pv.rinfo = null } }
    }
    Inline {
        visible: pv.rmsg !== ""; tone: pv.rok ? t.success : t.danger
        Row { width: parent.width; spacing: 8
              UiIcon { name: pv.rok ? "check" : "circle-alert"; size: 15; color: pv.rok ? t.success : t.danger; anchors.verticalCenter: parent.verticalCenter }
              Text { width: parent.width - (rs.visible ? rs.width + 40 : 30); wrapMode: Text.Wrap; color: t.ink; font.pixelSize: t.fsSmall; text: pv.rmsg
                     anchors.verticalCenter: parent.verticalCenter }
              UiButton { id: rs; visible: pv.rok; text: "Restart COBRA"; icon: "rotate-cw"; variant: "primary"; size: "sm"
                         onClicked: { win.flushRequested(); win.say("Restarting COBRA…"); ai.restartSoon() } } }
    }

    // ── other private data ──
    SettingsRow {
        title: "Brain lock"
        desc: pv.hasPin ? "PIN set — the Brain and the Me locker lock themselves when you leave them." : "Protects the Brain and your Me documents. Set one in Assistant → Brain (Ctrl+B)."
        note: pv.hasPin ? "" : "No PIN yet — anyone at this desk can open them"
        UiBadge { text: pv.hasPin ? "PIN set" : "No PIN"; icon: pv.hasPin ? "lock" : "lock-open"; tone: pv.hasPin ? "success" : "warning" }
    }
    SettingsRow {
        title: "Clipboard history"; desc: "Everything Klipper remembers you copied."
        UiButton { text: "Clear"; icon: "clipboard-x"; variant: "danger"; confirm: true; onClicked: { sys.clearClipboardAsync(); win.say("Clipboard history cleared") } }
    }
    SettingsRow {
        title: "Assistant chats"
        desc: pv.chatCount === 0 ? "No saved chats." : pv.chatCount + " saved chat" + (pv.chatCount === 1 ? "" : "s") + " on this laptop. The Brain and memories are kept."
        UiButton { text: "Delete all"; icon: "trash-2"; variant: "danger"; confirm: true; enabled: pv.chatCount > 0; onClicked: ai.clearSessions() }
    }
}
