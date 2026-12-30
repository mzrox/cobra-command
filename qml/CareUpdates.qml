// System → Updates: pending pacman / AUR / Flatpak updates, update-all in kitty, Arch news.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Item {
    id: cu
    property bool active: false
    property var d: ({})
    property string filter: "all"
    property real now: Date.now()
    ListModel { id: pkgModel }
    function g(cp) { return String.fromCodePoint(cp) }
    function n(k) { return ((d[k] || {}).list || []).filter(r => !r.ignored).length }
    function ago(ts) {
        if (!ts) return "never"
        const m = Math.round((now / 1000 - ts) / 60)
        return m < 1 ? "just now" : m < 60 ? m + " min ago" : m < 1440 ? Math.floor(m / 60) + " h " + (m % 60) + " min ago" : Math.floor(m / 1440) + " d ago"
    }
    function rebuild() {
        const rows = []
        for (const k of ["repo", "aur", "flatpak"]) {
            if (filter !== "all" && filter !== k) continue
            for (const r of ((d[k] || {}).list || []))
                rows.push({key: k + ":" + r.name, name: r.name, old: r.old || "", nu: r["new"] || "", src: k, ignored: !!r.ignored})
        }
        MS.sync(pkgModel, rows, "key")
    }
    function load(json) { d = JSON.parse(json); rebuild() }
    onFilterChanged: { rebuild(); plist.positionViewAtBeginning() }
    onActiveChanged: if (active) { now = Date.now(); load(care.updates()); care.checkUpdates(false) }
    Component.onCompleted: load(care.updates())
    Connections { target: care; function onUpdatesReady(json) { cu.load(json) } }
    Timer { interval: 60000; running: cu.active; repeat: true; onTriggered: cu.now = Date.now() }

    component SrcTile: Rectangle {
        id: st
        property string key
        property string label
        property int count: 0
        property string note: ""
        readonly property bool on: cu.filter === key
        Layout.fillWidth: true; Layout.preferredHeight: 62
        radius: 12
        color: on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], tma.pressed ? 0.24 : tma_hh.hovered ? 0.19 : 0.14)
             : tma.pressed ? Qt.rgba(1, 1, 1, 0.08) : tma_hh.hovered ? c.raised : Qt.rgba(1, 1, 1, 0.025)
        border.width: 1
        border.color: on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : tma_hh.hovered ? Qt.rgba(1, 1, 1, 0.12) : c.line
        scale: tma.pressed ? 0.97 : 1
        Behavior on color { ColorAnimation { duration: 70 } }
        Behavior on border.color { ColorAnimation { duration: 70 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
        Column {
            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
            spacing: 2
            Text { text: st.note !== "" ? "—" : st.count; color: st.on ? c.cyan : st.count > 0 ? c.ice : c.muted; font.family: c.mono; font.pixelSize: 20; font.bold: true }
            Text { text: st.note !== "" ? st.note : st.label; color: st.note !== "" ? c.amber : c.muted; font.family: c.sans; font.pixelSize: 11
                   font.weight: Font.DemiBold; font.letterSpacing: st.note !== "" ? 0 : 1.5 }
        }
        HoverHandler { id: tma_hh }
        MouseArea { id: tma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: cu.filter = cu.filter === st.key ? "all" : st.key }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 14

        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 16
            label: "PENDING UPDATES"; glyph: cu.g(0xF06B0); count: cu.d.checked ? (cu.d.total || 0) : -1
            action: cu.d.checking ? "checking…" : "CHECK NOW"; actionTip: "Check pacman, AUR and Flatpak now"
            onActionClicked: care.checkUpdates(true)
            ColumnLayout {
                anchors.fill: parent; anchors.leftMargin: 4; anchors.rightMargin: 4
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    SrcTile { key: "repo"; label: "OFFICIAL"; count: cu.n("repo")
                              note: (cu.d.repo && cu.d.repo.hint) ? "needs pacman-contrib" : (cu.d.repo && cu.d.repo.err) ? "check failed" : "" }
                    SrcTile { key: "aur"; label: "AUR"; count: cu.n("aur"); note: (cu.d.aur && cu.d.aur.err) ? "check failed" : "" }
                    SrcTile { key: "flatpak"; label: "FLATPAK"; count: cu.n("flatpak")
                              note: (cu.d.flatpak && cu.d.flatpak.missing) ? "not installed" : (cu.d.flatpak && cu.d.flatpak.err) ? "check failed" : "" }
                }
                Item {
                    Layout.fillWidth: true; Layout.preferredHeight: 20
                    Text { leftPadding: 12; text: "PACKAGE"; color: c.faint; font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 1.5 }
                    Text { x: parent.width * 0.42; text: "INSTALLED  →  NEW"; color: c.faint; font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 1.5 }
                    Text { anchors.right: parent.right; rightPadding: 14; text: cu.filter === "all" ? "ALL SOURCES" : "FILTER: " + cu.filter.toUpperCase()
                           color: cu.filter === "all" ? c.faint : c.cyan; font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 1.5 }
                }
                ListView {
                    id: plist
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true; spacing: 1
                    boundsBehavior: Flickable.StopAtBounds
                    flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                    model: pkgModel
                    ScrollBar.vertical: ThinBar {}
                    delegate: Rectangle {
                        id: pr
                        required property string name
                        required property string old
                        required property string nu
                        required property string src
                        required property bool ignored
                        width: plist.width - (plist.ScrollBar.vertical.visible ? 12 : 0); height: 30; radius: 8
                        color: pma_hh.hovered ? c.raised : "transparent"
                        opacity: ignored ? 0.45 : 1
                        Behavior on color { ColorAnimation { duration: 100 } }
                        HoverHandler { id: pma_hh }
                        MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                        Text { x: 12; width: parent.width * 0.42 - 20; anchors.verticalCenter: parent.verticalCenter; text: pr.name
                               color: c.ice; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 13 }
                        Row {
                            x: parent.width * 0.42; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                            width: parent.width * 0.58 - 80
                            Text { text: pr.old || "—"; color: c.muted; font.family: c.mono; font.pixelSize: 11; elide: Text.ElideRight; width: Math.min(implicitWidth, 150) }
                            Text { text: "→"; color: c.faint; font.family: c.mono; font.pixelSize: 11 }
                            Text { text: pr.nu; color: c.soft; font.family: c.mono; font.pixelSize: 11; elide: Text.ElideRight; width: Math.min(implicitWidth, 150) }
                        }
                        Chip { anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                               text: pr.ignored ? "ignored" : pr.src === "repo" ? "pacman" : pr.src
                               tint: pr.src === "aur" ? c.amber : pr.src === "flatpak" ? c.green : c.cyan }
                    }
                    Empty { visible: plist.count === 0
                            text: cu.d.checking && !cu.d.checked ? "checking pacman · AUR · flatpak…"
                                : !cu.d.checked ? "not checked yet" : "all up to date ✓" }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    Rectangle {                                      // filled accent: the one big action
                        id: upd
                        readonly property bool en: (cu.d.total || 0) > 0
                        Layout.preferredHeight: 36; Layout.preferredWidth: ut.implicitWidth + 40
                        radius: 18
                        opacity: en ? 1 : 0.45
                        color: !en ? c.raised : uma.pressed ? c.accentPress : uma_hh.hovered ? c.accentHover : c.cyan
                        scale: uma.pressed && en ? 0.95 : 1
                        Behavior on color { ColorAnimation { duration: 70 } }
                        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                        Text { id: ut; anchors.centerIn: parent; text: cu.g(0xF018D) + "  Update all"; color: upd.en ? "#03141a" : c.muted
                               font.family: c.sans; font.pixelSize: 13; font.weight: Font.DemiBold }
                        HoverHandler { id: uma_hh }
                        MouseArea { id: uma; anchors.fill: parent; hoverEnabled: true; enabled: upd.en; cursorShape: Qt.PointingHandCursor
                                    onClicked: care.updateAll() }
                    }
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; color: c.faint; font.family: c.mono; font.pixelSize: 11
                           text: "opens kitty: sudo pacman -Syu && yay -Sua && flatpak update — you type the password" }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 8
            spacing: 14
            Panel {
                Layout.fillWidth: true; Layout.preferredHeight: 280
                label: "ARCH NEWS"; glyph: cu.g(0xF0395)
                action: "↻"; actionTip: "Reload headlines"
                onActionClicked: care.refreshNews()
                Column {
                    anchors.fill: parent; anchors.leftMargin: 4; anchors.rightMargin: 4
                    spacing: 4
                    Repeater {
                        model: cu.d.news || []
                        Rectangle {
                            id: nr
                            required property var modelData
                            width: parent.width; height: nc.implicitHeight + 16; radius: 10
                            color: nma.pressed ? Qt.rgba(1, 1, 1, 0.08) : nma_hh.hovered ? c.raised : "transparent"
                            scale: nma.pressed ? 0.98 : 1
                            Behavior on color { ColorAnimation { duration: 70 } }
                            Behavior on scale { NumberAnimation { duration: 90 } }
                            Column {
                                id: nc
                                anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                spacing: 3
                                Text { width: parent.width; text: nr.modelData.title; color: nma_hh.hovered ? c.ice : c.soft; wrapMode: Text.WordWrap
                                       maximumLineCount: 2; elide: Text.ElideRight; font.family: c.sans; font.pixelSize: 12; font.weight: Font.Medium
                                       Behavior on color { ColorAnimation { duration: 70 } } }
                                Text { text: nr.modelData.date; color: c.faint; font.family: c.mono; font.pixelSize: 10 }
                            }
                            HoverHandler { id: nma_hh }
                            MouseArea { id: nma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: Qt.openUrlExternally(nr.modelData.link) }
                        }
                    }
                    Text { visible: (cu.d.news || []).length === 0; text: "no headlines yet (offline?)"; color: c.faint; font.family: c.mono; font.pixelSize: 11; leftPadding: 10 }
                    Text { width: parent.width; leftPadding: 10; topPadding: 6; wrapMode: Text.WordWrap; color: c.muted; font.family: c.sans; font.pixelSize: 11
                           text: "read these before a big update — some need manual steps." }
                }
            }
            Panel {
                Layout.fillWidth: true; Layout.fillHeight: true
                label: "STATUS"; glyph: cu.g(0xF0150)
                Column {
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6
                    spacing: 8
                    clip: true                                  // small windows: the tip just gets cut, never spills out of the card
                    Text { color: c.soft; font.family: c.mono; font.pixelSize: 12; text: (cu.d.checking ? "checking now…" : "checked " + cu.ago(cu.d.checked)) }
                    Text { color: c.muted; font.family: c.mono; font.pixelSize: 11; text: cfg.bgUpdates ? "re-checks every 6 h in the background" : "background checks are off — settings turns them on" }
                    Repeater {
                        model: ["repo", "aur", "flatpak"]
                        Text {
                            required property string modelData
                            readonly property var s: cu.d[modelData] || ({})
                            visible: !!(s.hint || s.err)
                            width: parent.width; wrapMode: Text.WordWrap; color: c.amber; font.family: c.mono; font.pixelSize: 11
                            text: (modelData === "repo" ? "official: " : modelData + ": ") + (s.hint ? "install with  " + s.hint : s.err || "")
                        }
                    }
                    Text { visible: cu.n("repo") > 0; width: parent.width; wrapMode: Text.WordWrap; color: c.faint; font.family: c.sans; font.pixelSize: 11
                           text: "tip: update often — big jumps on Arch are where things break." }
                }
            }
        }
    }
}
