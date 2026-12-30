"""Launcher: `shots` / `screenshots` → newest screenshots (Enter opens · Ctrl+Enter copies the image · Shift+Enter shows it in the folder)."""
import re

HELP = [("shots", "Newest screenshots  ·  Enter opens  ·  Ctrl+Enter copies the image", "shots ")]


def prefix(x, t, low):
    m = re.match(r"^(shots|screenshots?|screens)(?:\s+(.*))?$", low)
    if not m:
        return None
    sh = x.ctx.get("shots") if getattr(x, "ctx", None) else None
    if sh is None:
        return None
    q = (m.group(2) or "").strip()
    I = x.s._item
    out = [I("view", "Open the screenshot gallery", "Clipboard tab → Screenshots  ·  take, annotate, OCR, send to AI", "spectacle",
             {"type": "hook", "mod": "shots", "op": "gallery"}, "Screenshots", 100, key="shots:gallery")]
    n = 0
    for it in sh.items():
        if q and q not in it["name"].lower():
            continue
        out.append(I("file", it["name"], f"{it['ago']}  ·  Enter opens  ·  Ctrl+Enter copies the image", "image-png",
                     {"type": "open", "path": it["path"]}, "Screenshots", 99 - n, key="shot:" + it["path"],
                     ctrl={"label": "Copy image", "type": "hook", "mod": "shots", "op": "copy", "path": it["path"]},
                     alt={"label": "Show in folder", "type": "reveal", "path": it["path"]},
                     preview={"type": "file", "path": it["path"]}))
        n += 1
        if n >= 30:
            break
    if n == 0:
        out.append(I("info", "No screenshots match" if q else "No screenshots yet", "folders: " + ", ".join(sh.dirs), "spectacle",
                     {"type": "noop"}, "Screenshots", 1))
    return out


def run(x, a, it):
    sh = x.ctx.get("shots")
    if sh is None:
        return "wait"
    if a.get("op") == "gallery":
        sh.requestOpen()
        x.s.viewRequest.emit("clipboard")
        return "clear"
    if a.get("op") == "copy":
        import threading
        p = a.get("path", "")
        if sh._ours(p):
            threading.Thread(target=lambda: x.s.toast.emit(sh.copy_image(p)), daemon=True).start()
        return "wait"
    return "wait"
