// Settings → Background: everything COBRA may do while hidden (switches + on-demand status).
import QtQuick

Column {
    id: bg
    property bool active: false
    property var tts: ({})
    property int siteCount: 0
    function reload() {
        tts = JSON.parse(tt.state())
        siteCount = (JSON.parse(sites.list ? sites.list() : "[]") || []).length
    }
    onActiveChanged: if (active) reload()
    spacing: 0

    SettingsHead { title: "Background"; icon: "activity"
                   desc: "While hidden, COBRA only does what is switched on here. Everything else runs only when you open its page." }
    SettingsRow {
        title: "Time tracking"; desc: "Notes which app or project is active (window changes only, ~0% CPU). Paused when idle or locked."
        UiToggle { on: !!bg.tts.enabled; onToggled: { tt.setEnabled(!bg.tts.enabled); bg.reload() } }
    }
    SettingsRow {
        title: "Update checks"; desc: "Looks for Arch and AUR updates every 6 hours at idle priority, never in the first 20 minutes after login."
        UiToggle { on: cfg.bgUpdates; onToggled: cfg.setBgUpdates(!cfg.bgUpdates) }
    }
    SettingsRow {
        title: "Daily backup"; desc: "One encrypted backup a day at idle priority. Folder and restore are under Privacy & backup."
        UiToggle { on: cfg.privacy.daily; onToggled: cfg.privacy.setDaily(!cfg.privacy.daily) }
    }
    SettingsRow {
        title: "Site monitor"
        desc: bg.siteCount > 0 ? "Checks your " + bg.siteCount + (bg.siteCount === 1 ? " site" : " sites") + " every 10 minutes. Remove sites in Work to stop it."
                               : "Starts only once you add a site in Work."
        UiBadge { text: bg.siteCount > 0 ? "Every 10 min" : "Off"; icon: bg.siteCount > 0 ? "activity" : "circle-pause"; tone: bg.siteCount > 0 ? "success" : "neutral" }
    }
    SettingsRow {
        title: "AI models"; desc: "Load only when you use the assistant or a writing tool, and unload after the keep-alive time. Never at login."
        UiBadge { text: "On demand"; icon: "zap" }
    }
    SettingsRow {
        title: "Voice"; desc: "Starts when you press " + (voice.hotkey || "Meta+H") + " or the mic, and quits after 15 minutes unused."
        UiBadge { text: "On demand"; icon: "zap" }
    }
}
