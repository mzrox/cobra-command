// Home card: CPU / memory / disk / battery meters.
import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    label: "SYSTEM"; glyph: home.g(0xF035B)
    action: "MORE"; onActionClicked: win.go("system")
    Column {
        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
        spacing: 6
        Meter { width: parent.width; label: "CPU"; value: (win.stats.cpu ?? 0) + "%" + (win.stats.temp ? "  ·  " + win.stats.temp + "°" : ""); pct: win.stats.cpu ?? 0 }
        Meter { width: parent.width; label: "MEMORY"; value: (win.stats.memUsed || "") + " / " + (win.stats.memTotal || ""); pct: win.stats.mem ?? 0 }
        Meter { width: parent.width; label: "DISK  " + (win.stats.disks && win.stats.disks[0] ? win.stats.disks[0].mount : "")
                value: win.stats.disks && win.stats.disks[0] ? win.stats.disks[0].used + " / " + win.stats.disks[0].total : ""
                pct: win.stats.disks && win.stats.disks[0] ? win.stats.disks[0].pct : 0 }
        Meter { width: parent.width; visible: (win.stats.bat ?? -1) >= 0; label: win.stats.charging ? "BATTERY  ⚡" : "BATTERY"
                value: (win.stats.bat ?? 0) + "%" + (win.stats.batLeft ? "  ·  " + win.stats.batLeft : "")
                pct: win.stats.bat ?? 0; tint: (win.stats.bat ?? 100) < 20 && !win.stats.charging ? c.red : c.green }
        Text { width: parent.width; topPadding: 2; elide: Text.ElideRight; color: c.muted; font.family: c.mono; font.pixelSize: 11
               text: "↓ " + (win.stats.down || "") + "   ↑ " + (win.stats.up || "") + "   ·   up " + (win.stats.uptime || "") + (win.stats.ip ? "   ·   " + win.stats.ip : "") }
    }
}
