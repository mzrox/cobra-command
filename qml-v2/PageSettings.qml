// Settings — calm two-column layout: a sticky section list (scroll-spy) on the left, setting rows on the right.
// Sections live in Settings*.qml. Backend: settings.py (cfg), cfg.privacy (backup.py), voice, ai, tt, sites.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: page
    property bool active: false
    property int cur: 0
    property bool jumping: false
    readonly property var sections: [
        ["Appearance", "palette", secAppearance], ["Assistant", "sparkles", secAssistant], ["Voice", "audio-lines", secVoice],
        ["Background", "activity", secBackground], ["Places", "map-pin", secPlaces], ["Startup & shortcuts", "keyboard", secStartup],
        ["Privacy & backup", "shield-check", secPrivacy], ["About", "info", secAbout]]
    readonly property int navW: width < 860 ? 184 : 200

    Connections { target: cfg; function onToast(s) { win.say(s) } }
    function spy() {
        if (jumping) return
        const y = fl.contentY + 48
        let i = 0
        for (let k = 0; k < sections.length; k++) if (sections[k][2].y <= y) i = k
        if (fl.contentY >= fl.contentHeight - fl.height - 2 && fl.contentHeight > fl.height) {
            // at the bottom: the last section whose heading is on screen wins
            for (let k = sections.length - 1; k >= 0; k--) if (sections[k][2].y < fl.contentY + fl.height - 80) { i = Math.max(i, k); break }
        }
        cur = i
    }
    function jump(i) {
        cur = i
        const target = Math.max(0, Math.min(sections[i][2].y - 4, fl.contentHeight - fl.height))
        if (cfg.reduceMotion) { fl.contentY = target; return }
        jumping = true
        anim.to = target; anim.restart()
    }
    NumberAnimation { id: anim; target: fl; property: "contentY"; duration: t.slow + 80; easing.type: Easing.OutQuart; onFinished: page.jumping = false }

    // ── header ──
    Item {
        id: head
        x: 36; y: 28; width: parent.width - 72; height: 58
        Column {
            spacing: 6
            Text { text: "Settings"; color: t.ink; font.pixelSize: t.fsDisplay + 4; font.weight: Font.DemiBold; font.letterSpacing: -0.5 }
            Text { text: "Saved as you change them · stored in ~/.config/hud-command"; color: t.ink3; font.pixelSize: t.fsBody }
        }
    }

    // ── sticky section list ──
    Column {
        id: nav
        x: 36; y: head.y + head.height + 28; width: page.navW
        spacing: 2
        focus: true
        Keys.onUpPressed: page.jump(Math.max(0, page.cur - 1))
        Keys.onDownPressed: page.jump(Math.min(page.sections.length - 1, page.cur + 1))
        Repeater {
            model: page.sections
            UiRow {
                required property var modelData
                required property int index
                width: nav.width; dense: true
                icon: modelData[1]; title: modelData[0]
                selected: page.cur === index
                onClicked: { nav.forceActiveFocus(); page.jump(index) }
            }
        }
        Item { width: 1; height: 18 }
        Row {
            x: 12; spacing: 8
            UiKbd { keys: "↑ ↓"; anchors.verticalCenter: parent.verticalCenter }
            Text { text: "sections"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    // ── rows ──
    Flickable {
        id: fl
        anchors { left: nav.right; leftMargin: 40; right: parent.right; top: head.bottom; topMargin: 16; bottom: parent.bottom }
        contentHeight: body.height + 12 + Math.max(0, fl.height - secAbout.height - 16)   // the last section can scroll to the top
        clip: true; boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800
        onContentYChanged: page.spy()
        C.ScrollBar.vertical: UiScrollBar {}
        Column {
            id: body
            y: 12
            width: Math.min(720, fl.width - 36)
            spacing: 44
            SettingsAppearance { id: secAppearance; width: parent.width; active: page.active }
            SettingsAssistant { id: secAssistant; width: parent.width; active: page.active }
            SettingsVoice { id: secVoice; width: parent.width; active: page.active }
            SettingsBackground { id: secBackground; width: parent.width; active: page.active }
            SettingsPlaces { id: secPlaces; width: parent.width; active: page.active }
            SettingsStartup { id: secStartup; width: parent.width; active: page.active }
            SettingsPrivacy { id: secPrivacy; width: parent.width; active: page.active }
            SettingsAbout { id: secAbout; width: parent.width; active: page.active }
        }
    }
    // soft fade where rows scroll under the header
    Rectangle {
        anchors { left: fl.left; right: fl.right; top: fl.top }
        height: 16; visible: fl.contentY > 2
        gradient: Gradient { GradientStop { position: 0; color: t.surface } GradientStop { position: 1; color: Qt.alpha(t.surface, 0) } }
    }
}
