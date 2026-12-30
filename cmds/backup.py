"""Launcher: `backup` → encrypted backup now · `backups` → list them (Enter shows the file in its folder)."""
import os, time

HELP = [("backup", "Encrypted backup of COBRA's data now (chats, brain, journal, notes data, settings)", "backup"),
        ("backups", "List COBRA backups  ·  restore in Settings → Privacy", "backups")]


def _bk(x):
    cfg = x.ctx.get("cfg") if getattr(x, "ctx", None) else None
    return getattr(cfg, "_privacy", None)


def prefix(x, t, low):
    if low not in ("backup", "backups", "backup now", "back up"):
        return None
    bk = _bk(x)
    if bk is None:
        return None
    I = x.s._item
    if low != "backups":
        last = __import__("backup").load_state().get("last", 0)
        when = time.strftime("%d %b %H:%M", time.localtime(last)) if last else "never"
        return [I("action", "Back up COBRA now", f"encrypted · to {bk.dest().replace(os.path.expanduser('~'), '~', 1)}  ·  last: {when}",
                  "document-save", {"type": "hook", "mod": "backup", "op": "now"}, "Backup", 100, key="backup:now"),
                I("view", "Backup settings", "Settings → Privacy  ·  folder, daily schedule, recovery code, restore", "preferences-system",
                  {"type": "view", "arg": "settings"}, "Backup", 90, key="backup:settings")]
    import backup as B
    out = []
    for i, b in enumerate(bk.backups()[:30]):
        out.append(I("file", b["name"], f"{time.strftime('%a %d %b %Y %H:%M', time.localtime(b['mtime']))}  ·  {B.human(b['size'])}  ·  Enter shows it",
                     "package-x-generic", {"type": "reveal", "path": b["path"]}, "Backups", 99 - i, key="backup:" + b["path"]))
    if not out:
        out.append(I("info", "No backups yet", "type  backup  to make one  ·  folder: " + bk.dest().replace(os.path.expanduser("~"), "~", 1),
                     "document-save", {"type": "hook", "mod": "backup", "op": "now"}, "Backups", 1))
    return out


def run(x, a, it):
    bk = _bk(x)
    if bk is None:
        return "wait"
    if a.get("op") == "now":
        bk.backupNow()                                   # threaded; toast when done
        x.s.toast.emit("backing up…")
        return "clear"
    return "wait"
