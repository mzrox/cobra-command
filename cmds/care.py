"""System care launcher commands: updates · cleanup · storage / du · tidy downloads · startup."""
import json, os

import psutil

HELP = [
    ("updates", "Pending pacman / AUR / Flatpak updates, update all in kitty", "updates"),
    ("cleanup", "Reclaim space: package caches, orphans, trash, journal", "cleanup"),
    ("storage  ·  du", "Disk usage per drive, biggest folders & files", "storage"),
    ("tidy downloads", "Sort ~/Downloads into folders, find duplicates & old installers", "tidy downloads"),
    ("startup", "What starts at login, boot time, toggle autostart", "startup"),
]

WORDS = {
    "updates": "updates", "update": "updates", "upgrades": "updates", "pending updates": "updates", "system update": "updates",
    "cleanup": "cleanup", "clean up": "cleanup", "free space": "cleanup", "reclaim": "cleanup",
    "storage": "storage", "du": "storage", "disk usage": "storage", "biggest files": "storage", "big files": "storage",
    "tidy downloads": "downloads", "tidy": "downloads", "downloads tidy": "downloads", "clean downloads": "downloads", "sort downloads": "downloads",
    "startup": "startup", "autostart": "startup", "boot time": "startup", "login items": "startup", "startup apps": "startup",
}


def _open(x, tab, title, sub, icon, score=100):
    return x.s._item("view", title, sub, icon, {"type": "hook", "mod": "care", "tab": tab}, "System care", score, key=f"care:{tab}")


def prefix(x, t, low):
    tab = WORDS.get(low)
    if not tab:
        return None
    care = x.ctx.get("care")
    I = x.s._item
    if tab == "updates":
        try:
            d = json.loads(care.updates()) if care else {}
        except Exception:
            d = {}
        n = lambda k: len([r for r in (d.get(k) or {}).get("list", []) if not r.get("ignored")])
        sub = (f"{n('repo')} official · {n('aur')} AUR · {n('flatpak')} flatpak" if d.get("checked") else "not checked yet") + "  ·  open the list"
        out = [_open(x, "updates", f"{d.get('total', 0)} updates pending" if d.get("checked") else "Updates", sub, "system-software-update")]
        out.append(I("care", "Update all in kitty", "sudo pacman -Syu && yay -Sua && flatpak update — you type the password",
                     "utilities-terminal", {"type": "hook", "mod": "care", "do": "updateAll"}, "System care", 99, key="care:updateAll"))
        out.append(I("care", "Check for updates now", "pacman · AUR · flatpak in the background", "view-refresh",
                     {"type": "hook", "mod": "care", "do": "check"}, "System care", 98, key="care:check"))
        return out
    if tab == "cleanup":
        try:
            d = json.loads(care.cleanupCached()) if care else {}
        except Exception:
            d = {}
        sub = (f"~{d['totalH']} reclaimable" if d.get("totalH") else "package caches · orphans · trash · journal · thumbnails") + "  ·  open"
        return [_open(x, "cleanup", "Clean up disk space", sub, "edit-clear")]
    if tab == "storage":
        out = [_open(x, "storage", "Storage — biggest folders & files", "scan $HOME, drill into folders, trash big files", "drive-harddisk")]
        seen = set()
        for p in psutil.disk_partitions(all=False):                 # psutil is a statvfs: instant
            if p.device in seen or p.device.startswith("/dev/loop"):
                continue
            seen.add(p.device)
            try:
                u = psutil.disk_usage(p.mountpoint)
            except OSError:
                continue
            gb = lambda b: f"{b / 1024 ** 3:.1f}G"
            out.append(I("care", f"{p.mountpoint}   {u.percent:.0f}% used", f"{gb(u.used)} of {gb(u.total)} · {gb(u.free)} free · {p.fstype}",
                         "drive-harddisk", {"type": "hook", "mod": "care", "tab": "storage"}, "System care", 90 - len(seen), key=f"care:mnt:{p.mountpoint}"))
        return out
    if tab == "downloads":
        return [_open(x, "downloads", "Tidy ~/Downloads", "group by type · duplicates · old installers · sort into folders (with undo)", "folder-downloads")]
    if tab == "startup":
        return [_open(x, "startup", "Startup apps & boot time", "autostart entries · user services · systemd-analyze", "system-run")]
    return None


def run(x, a, it):
    care = x.ctx.get("care")
    if not care:
        return "wait"
    if a.get("do") == "updateAll":
        care.updateAll()
        return "hide"
    if a.get("do") == "check":
        care.checkUpdates(True)
        x.s.toast.emit("checking for updates…")
        care.requestTab("updates")
        x.s.viewRequest.emit("system")
        return "clear"
    tab = a.get("tab", "overview")
    care.requestTab(tab)
    x.s.viewRequest.emit("system")
    return "clear"
