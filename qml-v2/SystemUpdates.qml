// System → Updates: source readouts (official / AUR / Flatpak — click to filter), last-check instrument, filterable package
// list with installed → new versions, Arch news. "Update all" and "Check now" live in the page header.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "SystemSync.js" as MS

Item {
    id: up
    property bool active: false
    property var d: ({})
    property string src: "all"
    property real now: Date.now()
    readonly property bool checking: !!d.checking
    property string _raw: ""
    ListModel { id: pkgModel }

    function n(k) { return ((d[k] || {}).list || []).filter(r => !r.ignored).length }
    function ago(ts) {
        if (!ts) return "never"
        const m = Math.round((now / 1000 - ts) / 60)
        return m < 1 ? "just now" : m < 60 ? m + " min ago" : m < 1440 ? Math.floor(m / 60) + " h " + (m % 60) + " min ago" : Math.floor(m / 1440) + " d ago"
    }
    function agoShort(ts) {
        if (!ts) return ["—", ""]
        const m = Math.round((now / 1000 - ts) / 60)
        return m < 60 ? [String(Math.max(0, m)), "min"] : m < 1440 ? [String(Math.floor(m / 60)), "h"] : [String(Math.floor(m / 1440)), "d"]
    }
    function note(k) {
        const x = d[k] || {}
        return k === "flatpak" && x.missing ? "not installed" : x.hint ? (k === "repo" ? "needs pacman-contrib" : "needs yay") : x.err ? "check failed" : ""
    }
    function rebuild() {
        const q = filter.text.trim().toLowerCase(), rows = []
        for (const k of ["repo", "aur", "flatpak"]) {
            if (src !== "all" && src !== k) continue
            for (const r of ((d[k] || {}).list || []))
                if (!q || r.name.toLowerCase().indexOf(q) >= 0)
                    rows.push({key: k + ":" + (r.id || r.name), name: r.name, old: r.old || "", nu: r["new"] || "", src: k, ignored: !!r.ignored})
        }
        MS.sync(pkgModel, rows, "key")
    }
    function load(json) { if (json === _raw) return; _raw = json; d = JSON.parse(json); rebuild() }
    function focusMain() { filter.focusInput() }
    // new version with the unchanged prefix muted, so the part that changes stands out
    function diff(o, nu) {
        let i = 0
        while (i < o.length && i < nu.length && o[i] === nu[i]) i++
        while (i > 0 && /[0-9A-Za-z]/.test(nu[i - 1])) i--                 // break on a separator, not mid-number
        return "<font color='" + t.ink3 + "'>" + MS.esc(nu.slice(0, i)) + "</font>" + MS.esc(nu.slice(i))
    }
    onSrcChanged: { rebuild(); plist.positionViewAtBeginning() }
    onActiveChanged: if (active) { now = Date.now(); load(care.updates()); care.checkUpdates(false) }
    Component.onCompleted: load(care.updates())
    Connections { target: care; function onUpdatesReady(json) { up.load(json) } }
    Connections { target: filter.input; function onTextChanged() { up.rebuild() } }
    Timer { interval: 60000; running: up.active; repeat: true; onTriggered: up.now = Date.now() }

    component Source: SystemPanel {
        id: sp
        property string key: ""
        property string sub: ""
        readonly property int count: up.n(key)
        readonly property string warn: up.note(key)
        Layout.fillWidth: true; Layout.preferredWidth: 100; Layout.fillHeight: true
        pad: 12; clickable: true
        selected: up.src === key
        meta: sub
        onClicked: up.src = up.src === key ? "all" : key
        Column {
            width: parent.width; spacing: 6
            Text { text: !up.d.checked && !sp.warn ? "—" : String(sp.count); color: sp.count > 0 ? t.ink : t.ink3
                   font.family: t.mono; font.pixelSize: 26; font.weight: Font.Medium; font.features: { "tnum": 1 } }
            Row {
                spacing: 5
                UiIcon { visible: sp.warn !== ""; name: "triangle-alert"; size: 12; color: t.warning; anchors.verticalCenter: parent.verticalCenter }
                Text { text: sp.warn !== "" ? sp.warn : sp.selected ? "filtering · click to clear" : sp.count === 1 ? "update" : "updates"
                       color: sp.warn !== "" ? t.warning : t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            }
        }
        UiTooltip { target: sp; text: sp.selected ? "Show all sources" : "Show only " + sp.label.toLowerCase(); shown: sp.hovered; above: true }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 20

        // ── readouts ──
        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: false; Layout.preferredHeight: 96
            spacing: 8
            Source { key: "repo"; label: "Official"; icon: "package"; sub: "pacman" }
            Source { key: "aur"; label: "AUR"; icon: "hammer"; sub: (up.d.aur || {}).helper || "yay" }
            Source { key: "flatpak"; label: "Flatpak"; icon: "box"; sub: "flathub" }
            SystemPanel {
                Layout.fillWidth: true; Layout.preferredWidth: 120; Layout.fillHeight: true
                pad: 12; label: "Last check"; icon: "clock"; live: up.checking
                Column {
                    width: parent.width; spacing: 6
                    Row {
                        spacing: 4; visible: !up.checking
                        Text { id: av; text: up.agoShort(up.d.checked)[0]; color: t.ink; font.family: t.mono; font.pixelSize: 26; font.weight: Font.Medium; font.features: { "tnum": 1 } }
                        Text { text: up.agoShort(up.d.checked)[1] + (up.d.checked ? " ago" : ""); color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.baseline: av.baseline }
                    }
                    Row {
                        visible: up.checking; spacing: 8; height: 31
                        Item {
                            width: 8; height: 8; anchors.verticalCenter: parent.verticalCenter
                            Rectangle { anchors.centerIn: parent; width: 16; height: 16; radius: 8; color: Qt.alpha(t.accent, .22) }
                            Rectangle { anchors.centerIn: parent; width: 7; height: 7; radius: 3.5; color: t.accent }
                        }
                        Text { text: "Checking"; color: t.ink; font.pixelSize: t.fsTitle; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Text { width: parent.width; elide: Text.ElideRight; color: t.ink3; font.pixelSize: t.fsSmall
                           text: cfg.bgUpdates ? "Re-checks every 6 h" : "Background checks off" }
                }
            }
        }

        // ── list + news ──
        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: true
            spacing: 28

            Item {
                id: listCol
                Layout.fillWidth: true; Layout.fillHeight: true
                readonly property real xVer: Math.round(width * (width < 520 ? 0.36 : 0.42))

                Item {
                    id: bar
                    width: parent.width; height: 36
                    UiInput {
                        id: filter
                        width: Math.min(300, parent.width * 0.5); anchors.verticalCenter: parent.verticalCenter
                        icon: "search"; placeholder: "Filter packages"
                        Keys.onDownPressed: { plist.forceActiveFocus(); if (plist.currentIndex < 0) plist.currentIndex = 0 }
                    }
                    Row {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        Text { anchors.verticalCenter: parent.verticalCenter; color: t.ink3; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }
                               text: up.src === "all" && filter.text === "" ? (pkgModel.count ? pkgModel.count + " packages" : "")
                                                                            : pkgModel.count + " of " + (up.d.total || 0) + " shown" }
                        UiButton { visible: up.src !== "all" || filter.text !== ""; text: "Clear filter"; icon: "x"; variant: "ghost"; size: "sm"
                                   onClicked: { filter.text = ""; up.src = "all" } }
                    }
                }
                Item {
                    id: heads
                    anchors { left: parent.left; right: parent.right; top: bar.bottom; topMargin: 12 }
                    height: 26
                    Text { x: 12; anchors.verticalCenter: parent.verticalCenter; text: "Package"; color: t.ink3; font.pixelSize: t.fsSmall }
                    Text { x: listCol.xVer; anchors.verticalCenter: parent.verticalCenter; text: "Installed → new"; color: t.ink3; font.pixelSize: t.fsSmall }
                    Text { anchors { right: parent.right; rightMargin: 22; verticalCenter: parent.verticalCenter } text: "Source"; color: t.ink3; font.pixelSize: t.fsSmall }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: t.line }
                }
                ListView {
                    id: plist
                    anchors { left: parent.left; right: parent.right; top: heads.bottom; bottom: foot.top; topMargin: 4; bottomMargin: 8 }
                    clip: true; boundsBehavior: Flickable.StopAtBounds; pixelAligned: true
                    model: pkgModel; currentIndex: -1
                    keyNavigationEnabled: true
                    C.ScrollBar.vertical: UiScrollBar {}
                    Keys.onUpPressed: (e) => { if (currentIndex <= 0) filter.focusInput(); else decrementCurrentIndex() }
                    delegate: Rectangle {
                        id: pr
                        required property int index
                        required property string name
                        required property string old
                        required property string nu
                        required property string src
                        required property bool ignored
                        readonly property bool cur: plist.activeFocus && plist.currentIndex === index
                        width: plist.width - 10; height: 32; radius: t.r2
                        color: cur ? Qt.alpha(t.accent, .10) : rh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                        Behavior on color { ColorAnimation { duration: t.fast } }
                        opacity: ignored ? 0.5 : 1
                        HoverHandler { id: rh }
                        Rectangle { visible: pr.cur; width: 4; height: 4; radius: 2; color: t.accent; x: 3; anchors.verticalCenter: parent.verticalCenter }
                        Text { x: 12; width: listCol.xVer - 24; anchors.verticalCenter: parent.verticalCenter; text: pr.name; elide: Text.ElideRight
                               color: t.ink; font.pixelSize: t.fsBody }
                        Row {
                            x: listCol.xVer; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                            readonly property real avail: pr.width - listCol.xVer - 80
                            Text { text: pr.old || "—"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; elide: Text.ElideRight
                                   width: Math.min(implicitWidth, (parent.avail - 24) / 2) }
                            UiIcon { name: "arrow-right"; size: 12; color: t.ink4; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: up.diff(pr.old, pr.nu); textFormat: Text.StyledText; color: t.ink; font.family: t.mono; font.pixelSize: t.fsSmall
                                   elide: Text.ElideRight; width: Math.min(implicitWidth, (parent.avail - 24) / 2) }
                        }
                        UiBadge { anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                  text: pr.ignored ? "ignored" : pr.src === "repo" ? "pacman" : pr.src
                                  icon: pr.ignored ? "eye-off" : "" }
                    }
                    UiEmpty {
                        anchors.centerIn: parent
                        visible: plist.count === 0
                        icon: up.checking && !up.d.checked ? "loader-circle" : !up.d.checked ? "package" : (up.src !== "all" || filter.text !== "") ? "search" : "circle-check"
                        text: up.checking && !up.d.checked ? "Checking pacman, the AUR and Flatpak…"
                            : !up.d.checked ? "Not checked yet"
                            : (up.src !== "all" || filter.text !== "") ? "No packages match" : "Everything is up to date"
                        hint: !up.d.checked && !up.checking ? "Check now asks pacman, the AUR and Flatpak what’s new. Nothing is installed until you say so."
                            : up.d.checked && up.src === "all" && filter.text === "" ? "Checked " + up.ago(up.d.checked) + ". Updating often keeps Arch upgrades small." : ""
                        actionText: !up.d.checked && !up.checking ? "Check now" : ""
                        onAction: care.checkUpdates(true)
                    }
                }
                Row {
                    id: foot
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 12 }
                    height: 20; spacing: 8
                    UiIcon { name: "square-terminal"; size: 13; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                    Text { width: parent.width - 30; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter
                           color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                           text: "Update all opens kitty: sudo pacman -Syu && " + ((up.d.aur || {}).helper || "yay") + " -Sua && flatpak update — you type the password" }
                }
            }

            // ── news + status ──
            Flickable {
                id: side
                Layout.fillHeight: true
                Layout.preferredWidth: Math.round(Math.max(220, Math.min(320, up.width * 0.3)))
                contentHeight: sideCol.height
                clip: true; boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height + 1
                C.ScrollBar.vertical: UiScrollBar {}
                Column {
                    id: sideCol
                    width: side.width; spacing: 10
                    UiSection {
                        width: parent.width; title: "Arch news"
                        UiIconButton { icon: "refresh-cw"; tip: "Reload headlines"; box: 28; iconSize: 14; onClicked: care.refreshNews() }
                    }
                    Repeater {
                        model: up.d.news || []
                        Rectangle {
                            id: nr
                            required property var modelData
                            width: sideCol.width; height: nc.implicitHeight + 16; radius: t.r2
                            color: nm.pressed ? Qt.alpha(t.ink, .08) : nh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                            Behavior on color { ColorAnimation { duration: t.fast } }
                            Column {
                                id: nc
                                anchors { left: parent.left; right: ext.left; leftMargin: 10; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                spacing: 4
                                Text { width: parent.width; text: nr.modelData.title; color: nh.hovered ? t.ink : t.ink2; wrapMode: Text.Wrap
                                       maximumLineCount: 2; elide: Text.ElideRight; font.pixelSize: t.fsBody; lineHeight: 1.15 }
                                Text { text: nr.modelData.date; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
                            }
                            UiIcon { id: ext; name: "arrow-up-right"; size: 13; color: nh.hovered ? t.ink2 : t.ink4
                                     anchors { right: parent.right; rightMargin: 8; top: parent.top; topMargin: 10 } }
                            HoverHandler { id: nh; cursorShape: Qt.PointingHandCursor }
                            MouseArea { id: nm; anchors.fill: parent; onClicked: Qt.openUrlExternally(nr.modelData.link) }
                        }
                    }
                    Text { visible: (up.d.news || []).length === 0; width: parent.width; leftPadding: 10; wrapMode: Text.Wrap
                           text: "No headlines yet — they load once a day when you’re online."; color: t.ink3; font.pixelSize: t.fsSmall }
                    Text { width: parent.width; leftPadding: 10; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall; lineHeight: 1.3
                           text: "Read these before a big update — some need manual steps." }
                    UiDivider { width: parent.width }
                    Repeater {
                        model: ["repo", "aur", "flatpak"]
                        Row {
                            required property string modelData
                            readonly property var st: up.d[modelData] || ({})
                            visible: !!(st.hint || st.err) && !st.missing
                            width: sideCol.width; spacing: 8; leftPadding: 10
                            UiIcon { name: "triangle-alert"; size: 13; color: t.warning; y: 2 }
                            Text { width: parent.width - 40; wrapMode: Text.Wrap; color: t.ink2; font.pixelSize: t.fsSmall; lineHeight: 1.3
                                   text: (parent.modelData === "repo" ? "Official: " : parent.modelData === "aur" ? "AUR: " : "Flatpak: ")
                                         + (parent.st.hint ? "install with " : "") + (parent.st.hint || parent.st.err || "")
                                   font.family: parent.st.hint ? t.mono : t.sans }
                        }
                    }
                    Text { width: parent.width; leftPadding: 10; wrapMode: Text.Wrap; color: t.ink3; font.pixelSize: t.fsSmall; lineHeight: 1.3
                           text: up.d.checked ? "Last checked " + up.ago(up.d.checked) + (up.n("repo") > 30 ? ". Big jumps on Arch are where things break — update soon." : ".")
                                              : "Not checked yet." }
                }
            }
        }
    }
}
