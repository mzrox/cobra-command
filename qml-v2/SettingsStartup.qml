// Settings → Startup & shortcuts: start at login + the keyboard map.
import QtQuick

Column {
    id: su
    property bool active: false
    readonly property var keys: [
        ["Meta Space", "Open or hide COBRA"], ["Ctrl K", "Search or run a command"],
        ["Ctrl 1…6", "Home · Planner · Clipboard · System · Assistant · Work"], ["Ctrl 7", "Settings"], ["Ctrl 8", "Me"],
        ["Ctrl \\", "Collapse the sidebar"], ["Ctrl B", "Brain (in Assistant)"], ["Ctrl N", "New note"],
        [voice.hotkey ? voice.hotkey.replace("+", " ") : "Meta H", "Dictate"], ["Esc", "Close a popup, then hide"], ["Ctrl Q", "Quit COBRA"]]
    spacing: 0

    SettingsHead { title: "Startup & shortcuts"; icon: "keyboard"; desc: "COBRA lives in the background and is two keystrokes away." }
    SettingsRow {
        title: "Start at login"; desc: "Runs hidden in the background, ready on Meta+Space."
        UiToggle { on: cfg.autostart; onToggled: cfg.setAutostart(!cfg.autostart) }
    }
    Item {
        width: parent.width; height: kg.height + 30
        Rectangle { width: parent.width; height: 1; color: t.line }
        Grid {
            id: kg
            y: 15; width: parent.width; columns: width > 560 ? 2 : 1; columnSpacing: 24; rowSpacing: 10
            readonly property real cw: (width - (columns - 1) * columnSpacing) / columns
            Repeater {
                model: su.keys
                Item {
                    required property var modelData
                    width: kg.cw; height: 22
                    UiKbd { id: kk; keys: modelData[0]; anchors.verticalCenter: parent.verticalCenter }
                    Text { anchors { left: parent.left; leftMargin: 112; right: parent.right; verticalCenter: parent.verticalCenter }
                           text: modelData[1]; color: t.ink2; font.pixelSize: t.fsSmall; elide: Text.ElideRight }
                }
            }
        }
    }
}
